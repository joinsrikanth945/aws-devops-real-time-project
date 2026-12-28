# Chapter 7: The first pipeline

Goal: every push to our own GitLab starts a pipeline that builds TaskFlow, runs its 11 tests and builds and
smoke-tests the container image. A failing test turns the pipeline red and blocks the merge request.
Region: **eu-north-1 (Stockholm)**. Cost: about **$0.25 an hour** (GitLab + runner c7i-flex.large + NAT). Destroy at the end.
Shell: **PowerShell** (Windows). Run every command yourself, in order.
Before you start: chapters 5 and 6 work for you (backup in S3), and **Docker Desktop** is running.

## Words you'll need
| Word | Plain meaning |
|---|---|
| `.gitlab-ci.yml` | the file that describes the pipeline. GitLab reads it on every push |
| Pipeline / stage / job | the whole run / a step in order / one task inside a step (an assembly line, its stations, the workers) |
| Cache | files kept on the runner to speed up the next run (Maven's libraries): the parts shelf |
| Artifact | a result a job keeps and passes on (the jar, the test report) |
| Rules | decide when a job runs (images only from `main`) |
| Template (`extends`) | shared job settings, written once (`.maven`) |
| Merge request (MR) | asking to bring a branch into `main`; its pipeline must pass first |
| Docker-in-Docker (dind) | a Docker engine inside a job, so the job can build an image (needs a privileged runner) |
| Personal access token | a password replacement for pushing code to GitLab |

## The files
```
.gitlab-ci.yml                      stages build -> test -> image; workflow rules; compile, tests, container-image
ci\templates\maven.yml              the hidden ".maven" template: Maven image, local repository in the project, cache by pom.xml
ansible\roles\gitlab_runner\        privileged = true (Docker-in-Docker), concurrent = 1
terraform\envs\lab\terraform.tfvars runner_instance_type = "c7i-flex.large" (4 GB)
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
$gitlab = terraform -chdir=terraform/envs/lab output -raw gitlab_instance_id
```
Ansible (only the playbook name changes):
```powershell
docker run --rm -v "${PWD}\ansible:/ansible" -v "$env:USERPROFILE\.aws:/root/.aws" -w /ansible -e AWS_PROFILE -e AWS_REGION -e ANSIBLE_SSM_BUCKET -e GITLAB_BACKUP_BUCKET awsdp-ansible ansible-playbook <playbook>.yml
```

## 1. Build everything, with a bigger runner
Add to `terraform.tfvars`: `runner_instance_type = "c7i-flex.large"`.
```powershell
terraform -chdir=terraform/envs/lab plan "-out=tfplan"
terraform -chdir=terraform/envs/lab apply "tfplan"
aws ec2 describe-instances --filters "Name=tag:Project,Values=awsdp" "Name=instance-state-name,Values=running" --query "Reservations[].Instances[].[Tags[?Key=='Role']|[0].Value,InstanceType]" --output table --color off
```
Expected: `35 added`, then `gitlab | m7i-flex.large` and `gitlab-runner | c7i-flex.large`.

## 2. GitLab back from the backup
Wait until both servers are `Online` (`aws ssm describe-instance-information ...`), then run `gitlab.yml` and `gitlab-restore.yml`.
Expected: `Restored ..._19.7.0_gitlab_backup.tar`, `failed=0`. Your root password and projects are back.

## 3. The runner
- If the newest backup was made **before** the runner existed (first time): GitLab -> Admin -> CI/CD -> Runners -> Create instance runner
  (Run untagged jobs, `awsdp-central-runner`), copy the token and store it:
  ```powershell
  $s = Read-Host "Paste the runner token" -AsSecureString
  $t = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))
  aws ssm put-parameter --name /gitlab/awsdp/runner-token --type SecureString --value $t --overwrite --query Version --output text
  Remove-Variable s, t
  ```
- If the backup already contains the runner (from this chapter on): skip that, the token in SSM still works.

Run `runner.yml`. Expected: `Verifying runner... is valid`. Optional check on the runner (`aws ssm start-session --target <runner id>`):
`sudo grep -E "privileged|concurrent" /etc/gitlab-runner/config.toml` -> `concurrent = 1`, `privileged = true`.

## 4. TaskFlow into GitLab
Open the tunnel (chapter 5, step 5) in its own window. In GitLab:
1. Admin -> Settings -> CI/CD -> Continuous Integration and Deployment: untick **Default to Auto DevOps pipeline** -> Save.
2. New project -> Create blank project: namespace `root`, name `taskflow`, Private, **untick "Initialize repository with a README"**.
3. Avatar -> Edit profile -> Access tokens -> Generate token -> **Legacy token**: `pc-push`, 1 month, `read_repository` + `write_repository`. Copy it.
```powershell
git remote add gitlab http://localhost:8929/root/taskflow.git
git config credential.allowUnsafeRemotes true            # http is fine here: the SSM tunnel is encrypted
git config credential.http://localhost:8929.provider generic
git remote -v
git push gitlab main                                     # user root, password = the token
```

## 5. The first pipeline
```powershell
git add .gitlab-ci.yml ci ansible/roles/gitlab_runner
git commit -m "Chapter 7: first pipeline (build, test, image), Maven template, runner allows Docker-in-Docker"
git push gitlab main
```
GitLab -> taskflow -> Build -> Pipelines. Expected: `compile`, `tests`, `container-image` green; Tests tab: 11 tests, 0 failures;
`container-image` log: `taskflow-api:<commit>` (about 276 MB), `health: starting` ... `health: healthy`, `Job succeeded`.

## 6. Run it again: the cache
Build -> Pipelines -> New pipeline -> `main`. Compare in Build -> Jobs: `compile` 0:28 -> 0:10.
The `tests` log shows `Restoring cache` ... `Successfully extracted cache`.

## 7. Break it on purpose
Settings -> Merge requests -> Merge checks: tick **Pipelines must succeed** -> Save.
```powershell
git switch -c break-a-test
notepad app\src\test\java\com\sreekode\taskflow\task\TaskServiceTest.java   # line 33: TODO -> DONE
git commit -am "Break a test on purpose (chapter 7 demo)"
git push gitlab break-a-test
```
Create the merge request (`break-a-test` -> `main`). Expected: `tests` red, no image job, "Merge blocked: Pipeline must succeed",
test report: 1 failed (`createTrimsTheTitleAndStartsAsTodo`, expected DONE but was TODO). Then close the MR and clean up:
```powershell
git switch main
git branch -D break-a-test
git push gitlab --delete break-a-test
```

## 8. Backup, destroy, check
Close the tunnel window, run `gitlab-backup.yml` (the new backup holds taskflow, its pipelines and the runner), then:
```powershell
terraform -chdir=terraform/envs/lab destroy      # type exactly: yes
```
Check as in chapter 6, step 8: no servers, no NAT, no loose disks; the backups stay.

## Pitfalls we hit
- **`image name should be a string` / `yaml invalid`**: a job called `image`. `image`, `stages`, `variables`, `default`, `include`, `workflow` ... are
  reserved top-level keywords. Rename the job (`container-image`). GitLab's **Pipeline editor** checks the file before you commit.
- **`Unencrypted HTTP is not recommended for GitLab`**: Git Credential Manager refuses to store passwords for http. Here the http traffic runs inside
  the encrypted SSM tunnel, so allow it for this repository: `git config credential.allowUnsafeRemotes true`.
- **`rejected ... (fetch first)` on the first push**: the project was created with a README. For a brand-new project only: allow force push on `main`
  (Settings -> Repository -> Protected branches), `git push gitlab main --force`, then switch force push off again.
- **"You must select different branches"** when creating a merge request: the branch hasn't been pushed yet (`git push gitlab break-a-test`).
- **Auto DevOps**: without your own `.gitlab-ci.yml`, GitLab may start its own pipeline. Switch the default off before the first push.
- **Docker-in-Docker starts empty every time**: the image job downloads Java and Maven libraries again. Chapter 8 stops building the jar twice.
- **Your `main` is ahead of chapter 7** (later chapters' pipeline needs Vault, Artifactory, SonarQube): push the chapter 7 version only, `git push gitlab ch07-the-first-pipeline^{commit}:refs/heads/main`. Your local files stay as they are.
- **The web editor's commit went to `main`** instead of a new branch: choose **Commit to a new branch** in the commit box. To undo a bad commit on `main`: Commits -> the commit -> Options -> Revert.
- **`git credential reject` says "missing protocol field"** in Windows PowerShell: skip it; a refused old token is forgotten and the next push asks again.
- **"Close merge request"** is in the **⋮** menu at the top right of the merge request in newer GitLab.
