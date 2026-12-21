# Chapter 8: Artifacts and secrets

Goal: the pipeline on `main` stores every image and jar in our own **Artifactory** (JFrog Container Registry, free edition),
and gets the Artifactory login from **Vault**, never from GitLab. Branches and merge requests are refused by Vault.
Region: **eu-north-1 (Stockholm)**. Cost: about **$0.35 an hour** (GitLab + runner + tools server + NAT). Stop or destroy at the end.
Shell: **PowerShell** (Windows). Run every command yourself, in order.
Before you start: chapters 5 to 7 work for you (backup in S3, `gitlab` remote, `pc-push` token), and **Docker Desktop** is running.

## Words you'll need
| Word | Plain meaning |
|---|---|
| Artifact repository | a warehouse for build results (images, jars), each kept with its version: Artifactory |
| Repository (in Artifactory) | one shelf in the warehouse: `taskflow-docker-local` for images, `taskflow-generic-local` for jars |
| Permission | who may do what on which shelves (`gitlab-ci`: read, annotate, deploy, delete/overwrite) |
| Vault | a safe for secrets. It hands a secret out only to someone who proves who they are |
| Seal / unseal | Vault starts locked after every start; the unseal key unlocks it |
| ID token (JWT) | a short-lived badge GitLab signs for one job: "I am root/taskflow, branch main" |
| Bound claims | Vault's rule which badges are accepted (`project_path`, `ref`, `ref_type`, `ref_protected`) |
| Checksum | a file's fingerprint; if it matches after the upload, the file arrived undamaged |

## The files
```
terraform\modules\tools-server\        EC2 m7i-flex.large, fixed IP 10.20.128.50, 40 GB disk, ports 8082/8200 for the runner only
terraform\envs\lab\                    enable_tools = true; outputs tools_instance_id, artifactory_tunnel_command, vault_tunnel_command
ansible\tools.yml + roles\tools\       Docker Compose: Artifactory JCR 7.117.14 + PostgreSQL 16 + Vault; repositories (YAML); Vault init,
                                       unseal, secret, policy, JWT login, role taskflow-main
app\Dockerfile.ci                      the image from the tested jar (no second Maven build)
.gitlab-ci.yml                         container-image: build, smoke test, Vault login, docker push, jar upload with checksums;
                                       vault-denies-branches: proves that branches are refused
```

## 0. Every new PowerShell window
```powershell
cd D:\Projects\aws-devops-platform
$env:AWS_PROFILE = "awsdp"; $env:AWS_REGION = "eu-north-1"
aws sts get-caller-identity --query Arn --output text   # signed in? if not: aws login --profile awsdp
```
After the apply:
```powershell
$env:ANSIBLE_SSM_BUCKET   = terraform -chdir=terraform/envs/lab output -raw artifacts_bucket
$env:GITLAB_BACKUP_BUCKET = terraform -chdir=terraform/envs/lab output -raw backup_bucket
```
Ansible (only the playbook name changes):
```powershell
docker run --rm -v "${PWD}\ansible:/ansible" -v "$env:USERPROFILE\.aws:/root/.aws" -w /ansible -e AWS_PROFILE -e AWS_REGION -e ANSIBLE_SSM_BUCKET -e GITLAB_BACKUP_BUCKET awsdp-ansible ansible-playbook <playbook>.yml
```
The image needs `community.aws` (new in `ansible\requirements.yml`): rebuild it once (`docker build -t awsdp-ansible ansible`, as in chapter 5).

## 1. Build everything, with the tools server
Add to `terraform.tfvars`: `enable_tools = true`.
```powershell
terraform -chdir=terraform/envs/lab plan "-out=tfplan"
terraform -chdir=terraform/envs/lab apply "tfplan"
```
Expected: `44 added`, three servers: `gitlab`, `gitlab-runner`, `tools`.

## 2. GitLab and the runner back
Wait until the three servers are `Online` in SSM, then run `gitlab.yml`, `gitlab-restore.yml` and `runner.yml`.
Expected: `Restored ..._gitlab_backup.tar`, projects 2, runners 1, `failed=0`. The token in SSM still works (the backup holds the runner).

## 3. Artifactory and Vault
Run `tools.yml` (first time about 10 minutes: it downloads about 1.5 GB of images). It
- creates the passwords in SSM (`/tools/awsdp/...`, never printed), starts Artifactory, PostgreSQL and Vault,
- accepts the licence, replaces the admin password, creates the two repositories,
- initialises Vault (unseal key and root token into SSM), unseals it, stores the pipeline's Artifactory login,
- writes the policy `taskflow-ci` (read that one secret) and the role `taskflow-main`.

Expected: `failed=0` and the role printed back: `bound_audiences: awsdp-vault`, `project_path: root/taskflow`, `ref: main`,
`ref_protected: 'true'`, `ref_type: branch`, `token_policies: taskflow-ci`.

## 4. The pipeline user, by hand (free edition)
The free JFrog Container Registry blocks the REST calls for users and permissions, so these are clicks.
Open the tunnel in its own window (`terraform -chdir=terraform/envs/lab output -raw artifactory_tunnel_command`, run the printed command),
then put the admin password on the clipboard and open `http://localhost:8082` (user `admin`):
```powershell
aws ssm get-parameter --name /tools/awsdp/artifactory-admin-password --with-decryption --query Parameter.Value --output text | Set-Clipboard
```
1. Administration -> User Management -> Users -> New User: `gitlab-ci`, `gitlab-ci@awsdp.local`, a new password (not one you use elsewhere),
   untick **Can Update Profile** -> Save.
2. Store the same password in SSM, **one line at a time** (it shows `*` while you type):
   ```powershell
   $p = Read-Host "gitlab-ci password" -AsSecureString
   aws ssm put-parameter --name /tools/awsdp/artifactory-ci-password --type SecureString --overwrite --value ([System.Net.NetworkCredential]::new('', $p).Password)
   Remove-Variable p
   ```
3. Administration -> User Management -> Permissions -> New Permission: `taskflow-ci`; Resources: `taskflow-docker-local`, `taskflow-generic-local`;
   Users: `gitlab-ci` with **Read, Annotate, Deploy/Cache, Delete/Overwrite** -> Create.
4. Test the login with the password from SSM, then copy it into Vault:
   ```powershell
   docker run --rm -v "${PWD}\ansible:/ansible" -v "$env:USERPROFILE\.aws:/root/.aws" -w /ansible -e AWS_PROFILE -e AWS_REGION -e ANSIBLE_SSM_BUCKET awsdp-ansible ansible tools -m uri -a "url=http://localhost:8082/artifactory/api/repositories url_username=gitlab-ci url_password={{ lookup('amazon.aws.ssm_parameter','/tools/awsdp/artifactory-ci-password',decrypt=true) }} force_basic_auth=true"
   ```
   Expected: `SUCCESS`, `status: 200`, both repositories listed. Then run `tools.yml` again: its last line says
   `Pipeline user 'gitlab-ci' in Artifactory: logs in with the SSM password`.

## 5. The pipeline stores image and jar
Open the GitLab tunnel (`gitlab_tunnel_command`) in a third window.
```powershell
git add .
git commit -m "Chapter 8: tools server (Artifactory + Vault); pipeline stores image and jar with a login from Vault"
git push gitlab main
```
GitLab -> taskflow -> Build -> Pipelines: three stages. The `container-image` log shows `health: healthy`,
`Vault: Artifactory login for user gitlab-ci received (the password is never printed)`, `Login Succeeded`, the layers `Pushed`,
the digest, and the jar's address. In Artifactory (Artifacts): `taskflow-docker-local/taskflow-api/<commit>` and
`taskflow-generic-local/taskflow/<commit>/taskflow.jar`, both **Deployed By: gitlab-ci**. The SHA-256 of `manifest.json` equals the digest in the log.

## 6. Proof: branches get nothing
```powershell
git switch -c jar-checksums
# change something real, for example the jar upload with checksums in .gitlab-ci.yml
git commit -am "Pipeline: upload the jar with its checksums"
git push gitlab jar-checksums
```
Create the merge request. Its pipeline has no image stage. The job `vault-denies-branches` ends with
`Vault answered HTTP 400: ... claim "ref" does not match any associated bound claim values` and
`Refused, as it should be`. Merge it: the main pipeline stores the new jar, now with `SHA-256 / SHA-1 / MD5 (Uploaded: Identical)`.
```powershell
git switch main
git pull gitlab main
git branch -d jar-checksums
git fetch gitlab --prune
```

## 7. Backup, push, stop or destroy
Close the tunnel windows, run `gitlab-backup.yml`, then `git push origin main`.
- Next session within a day or two: **stop** the three servers (`aws ec2 stop-instances --instance-ids <gitlab> <runner> <tools>`).
  After `start-instances`, run `tools.yml` once: Vault starts sealed, the playbook unseals it.
- Longer break: `terraform -chdir=terraform/envs/lab destroy`. Next time Artifactory starts empty: repeat step 4 (user and permission).
  Vault is initialised again automatically, with new keys in SSM.

## Pitfalls we hit
- **`This REST API is available only in Artifactory Pro`** (HTTP 400): the free edition blocks creating repositories, users and permissions by API.
  Repositories work as YAML through `PATCH /artifactory/api/system/configuration`; the user and permission are clicks in the UI.
  An admin token from the older token endpoint does not help: the Access service rejects it (`Invalid token, audience`).
- **Vault `permission denied` on `/vault/config`, container restarting**: Vault runs as user 100 in its image. Its folders on the server must
  belong to `100:1000`, not root.
- **Artifactory stuck on "warming up", `jfcfg` / `jfrt` UNHEALTHY, `Pool is empty, failed to create connection`**: PostgreSQL could not read its
  own data folder (`could not open file "global/pg_filenode.map": Permission denied`). Our folder task reset `/opt/tools/postgres` to root on
  every run. The folder must belong to PostgreSQL (user 70) with mode `0700`. It looked like a broken Artifactory version; it was our playbook.
- **`docker login` -> `503 Service Unavailable` on `/v2/`**: the same unhealthy Artifactory. Check `/router/api/v1/system/health` first.
- **Ansible ad-hoc command `timeout` / `UNREACHABLE` on a long command**: the SSM connection gives up after about 60 silent seconds.
  Use `-B 900 -P 15` (run in the background, check every 15 seconds) for downloads and restarts.
- **`{{.Names}}` in an ad-hoc command**: Ansible reads `{{ }}` as its own template. Leave out Docker's `--format` there.
- **`Invalid bucket name ""`**: `ANSIBLE_SSM_BUCKET` is empty in this window. Set it again (step 0).
- **Pasting several lines at a `Read-Host` prompt**: the prompt takes the next line break as an empty password. Paste one line at a time.
- **Chrome fills in a saved password** in the new-user form: check the number of dots, or type the password yourself.
- **`Client did not publish a checksum value`** in Artifactory: send `X-Checksum-Sha256`, `X-Checksum-Sha1` and `X-Checksum` with the upload.
