# Chapter 6: Gitaly, backups and central runners

Goal: give GitLab a separate data disk for its repositories (Gitaly), back it up to S3, **prove** the backup
with a real restore drill (server and disk destroyed), and add a central runner on its own server.
Region: **eu-north-1 (Stockholm)**. Cost: about **$0.20 an hour** (GitLab + runner + NAT). Destroy at the end.
The backup bucket stays (a few cents a month; old backups delete themselves after 14 days).
Shell: **PowerShell** (Windows). Run every command yourself, in order.
Before you start: Chapter 5 works for you, and **Docker Desktop** is running.

## Words you'll need
| Word | Plain meaning |
|---|---|
| Gitaly | the part of GitLab that stores the Git repositories |
| EBS volume | a virtual disk that can be detached from one server and attached to another (a filing cabinet) |
| gitlab-backup | GitLab's backup: repositories, database, uploads, in one `.tar` file |
| gitlab-secrets.json | GitLab's key file. **Not** in the backup above. Without it, CI variables, tokens and 2FA can't be decrypted |
| Restore drill | destroy on purpose, restore, and check: the fire drill for your backups |
| Runner | the worker that runs pipeline jobs, here in Docker containers on its own server |
| Runner token (`glrt-...`) | the runner's badge to join GitLab. Kept in SSM Parameter Store, never in a file |
| SecureString | an encrypted value in SSM Parameter Store |

## The files
```
cloudformation\bootstrap.yaml               + BackupBucket (versioned, encrypted, 14-day expiry) + HTTPS-only policy
terraform\modules\gitlab-server\            + data disk on /dev/sdf, backup-bucket permission, port 8929 from the runner only
terraform\modules\gitlab-runner\            the runner server (t3.small, SSM role, no inbound rules)
terraform\envs\lab\                         gitlab_data_disk_gb, enable_backups, enable_runner
ansible\roles\gitlab\tasks\data_disk.yml    format (only if empty), mount by UUID, fstab with nofail
ansible\roles\gitlab\templates\gitlab.rb.j2 + Gitaly storage path, backups to S3 with the server's IAM role
ansible\gitlab-backup.yml                   gitlab-backup create + gitlab-ctl backup-etc -> S3
ansible\gitlab-restore.yml                  newest backup + config from S3, version check, secrets first, restore, gitlab:check
ansible\runner.yml + roles\gitlab_runner\   Docker, gitlab-runner, register with the token from SSM, verify
```

## 0. Every new PowerShell window
```powershell
cd D:\Projects\aws-devops-platform
$env:AWS_PROFILE = "awsdp"
$env:AWS_REGION = "eu-north-1"
aws sts get-caller-identity --query Arn --output text   # signed in? if not: aws login --profile awsdp
```
After the apply in step 2, also:
```powershell
$env:ANSIBLE_SSM_BUCKET   = terraform -chdir=terraform/envs/lab output -raw artifacts_bucket
$env:GITLAB_BACKUP_BUCKET = terraform -chdir=terraform/envs/lab output -raw backup_bucket
$gitlab = terraform -chdir=terraform/envs/lab output -raw gitlab_instance_id
```
Every Ansible command in this guide uses the same `docker run` start; only the playbook name changes:
```powershell
docker run --rm -v "${PWD}\ansible:/ansible" -v "$env:USERPROFILE\.aws:/root/.aws" -w /ansible -e AWS_PROFILE -e AWS_REGION -e ANSIBLE_SSM_BUCKET -e GITLAB_BACKUP_BUCKET awsdp-ansible ansible-playbook <playbook>.yml
```
If you built the image in chapter 5 before `botocore[crt]` was added, rebuild it once: `docker build -t awsdp-ansible ansible`.

## 1. The backup bucket (CloudFormation change set)
```powershell
aws cloudformation create-change-set --stack-name awsdp-bootstrap --change-set-name ch06-backups --template-body file://cloudformation/bootstrap.yaml --parameters "ParameterKey=Project,UsePreviousValue=true" "ParameterKey=ArtifactRetentionDays,UsePreviousValue=true" "ParameterKey=BackupRetentionDays,ParameterValue=14"
aws cloudformation wait change-set-create-complete --stack-name awsdp-bootstrap --change-set-name ch06-backups
aws cloudformation describe-change-set --stack-name awsdp-bootstrap --change-set-name ch06-backups --query "Changes[].ResourceChange.[Action,LogicalResourceId,Replacement]" --output table --color off
```
Expected: two rows, both `Add`: `BackupBucket`, `BackupBucketPolicy`. Then:
```powershell
aws cloudformation execute-change-set --stack-name awsdp-bootstrap --change-set-name ch06-backups
aws cloudformation wait stack-update-complete --stack-name awsdp-bootstrap
aws cloudformation describe-stacks --stack-name awsdp-bootstrap --query "Stacks[0].[StackStatus, Outputs[?contains(OutputKey,'Backup')].OutputKey]" --output text
```
Expected: `UPDATE_COMPLETE`, `BackupBucketArn BackupBucketName`.
Why CloudFormation and not Terraform: `terraform destroy` must never delete the backups.

## 2. Data disk, backups and runner on (Terraform)
Add to `terraform\envs\lab\terraform.tfvars`:
```hcl
gitlab_data_disk_gb = 20
enable_backups      = true
enable_runner       = true
```
```powershell
terraform -chdir=terraform/envs/lab init "-backend-config=backend.hcl"
terraform -chdir=terraform/envs/lab plan "-out=tfplan"
terraform -chdir=terraform/envs/lab apply "tfplan"
aws ssm describe-instance-information --query "InstanceInformationList[].[InstanceId,PingStatus,PlatformName]" --output table --color off
```
Expected: `Plan: 35 to add` (chapter 5's 25 + disk, attachment, backup permission, runner ingress rule + 6 runner resources),
then two servers `Online`.

## 3. GitLab on the data disk
Run `gitlab.yml` (see step 0). Expected: `failed=0`, with `Create a filesystem (only on a brand-new, empty disk)` -> changed.
Check on the server:
```powershell
aws ssm start-session --target $gitlab
```
```bash
df -h /var/opt/gitlab-data
lsblk -o NAME,SIZE,MOUNTPOINT
sudo ls -la /var/opt/gitlab-data/repositories
exit
```
Expected: the 20 GB disk mounted at `/var/opt/gitlab-data`, `repositories` owned by `git`, with Gitaly's `+gitaly` folder.

## 4. Something worth backing up
Open the tunnel (separate window, chapter 5 step 5), sign in, change the root password, then:
create project `backup-test` (with README), add `proof.txt` with one line, commit. Note the commit ID.

## 5. Backup
Run `gitlab-backup.yml`. Expected at the end:
```
... 920.0 KiB 1797764177_2026_12_20_19.7.0_gitlab_backup.tar
...  30.0 KiB config/gitlab_config_1797764196_2026_12_20.tar
```
The backup name holds the GitLab version (19.7.0): a restore needs exactly that version.

## 6. Restore drill
Destroy and rebuild the server **and** the data disk:
```powershell
aws ec2 stop-instances --instance-ids $gitlab --query "StoppingInstances[].CurrentState.Name" --output text
aws ec2 wait instance-stopped --instance-ids $gitlab
terraform -chdir=terraform/envs/lab plan "-replace=module.gitlab_server[0].aws_instance.this" "-replace=module.gitlab_server[0].aws_ebs_volume.data[0]" "-out=tfplan"
terraform -chdir=terraform/envs/lab apply "tfplan"
$gitlab = terraform -chdir=terraform/envs/lab output -raw gitlab_instance_id
```
Expected: `Plan: 3 to add, 0 to change, 3 to destroy` (server, disk, attachment). Nothing else is touched.
Run `gitlab.yml` again (fresh, empty GitLab), then prove it's empty:
```powershell
aws ssm start-session --target $gitlab
```
```bash
sudo gitlab-rails runner "puts 'Projects: ' + Project.count.to_s"
exit
```
Expected: `Projects: 0`. Now restore: run `gitlab-restore.yml`. Expected: `failed=0`, `Restored ..._19.7.0_gitlab_backup.tar with the secrets from gitlab_config_....tar`.
Open a new tunnel, sign in with the password you set **before** the backup: `backup-test` is back, with the same commit ID and the original timestamps.

## 7. The central runner
In GitLab: **Admin -> CI/CD -> Runners -> Create instance runner**, tick "Run untagged jobs", description `awsdp-central-runner`, **Create runner**, copy the token (don't screenshot it). Store it, hidden:
```powershell
$s = Read-Host "Paste the runner token" -AsSecureString
$t = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))
aws ssm put-parameter --name /gitlab/awsdp/runner-token --type SecureString --value $t --overwrite --query Version --output text
Remove-Variable s, t
aws ssm describe-parameters --parameter-filters "Key=Name,Values=/gitlab/awsdp/runner-token" --query "Parameters[].[Name,Type]" --output table --color off
```
Run `runner.yml`. Expected: `failed=0` and `Verifying runner... is valid`. In GitLab: **Admin -> CI/CD -> Runners**: `awsdp-central-runner` **Online**, Idle.
Its first job comes in chapter 7.

## 8. End of session
Close the tunnel window (Ctrl + C), then:
```powershell
aws ec2 stop-instances --instance-ids $gitlab --query "StoppingInstances[].CurrentState.Name" --output text
aws ec2 wait instance-stopped --instance-ids $gitlab
terraform -chdir=terraform/envs/lab destroy      # type exactly: yes
```
Expected: `35 destroyed`. Check:
```powershell
aws ec2 describe-instances --filters "Name=tag:Project,Values=awsdp" "Name=instance-state-name,Values=running,pending,stopping,stopped" --query "Reservations[].Instances[].InstanceId" --output text
aws ec2 describe-nat-gateways --filter "Name=state,Values=available,pending" --query "NatGateways[].NatGatewayId" --output text
aws ec2 describe-volumes --filters "Name=status,Values=available" --query "Volumes[].VolumeId" --output text
aws s3 ls "s3://$env:GITLAB_BACKUP_BUCKET" --recursive --human-readable
```
The first three print nothing; the last one still shows the backup.

## Pitfalls we hit
- **Exported credentials expire after about 15 minutes.** A long playbook failed with `403 ... TerminateSession ... Forbidden` while GitLab was installing. Fix: don't export credentials; mount your `.aws` folder (`-v "$env:USERPROFILE\.aws:/root/.aws"` + `-e AWS_PROFILE`), so the container renews them itself. That needs `botocore[crt]` in the image (`MissingDependencyException ... botocore[crt]` otherwise).
- **Old exported variables break `aws` in the same window** ("refreshed credentials are still expired"): `Remove-Item env:AWS_ACCESS_KEY_ID, env:AWS_SECRET_ACCESS_KEY, env:AWS_SESSION_TOKEN, env:AWS_CREDENTIAL_EXPIRATION`.
- **SSM parameter names may not start with `aws` or `ssm`** (`No access to reserved parameter name`). `/awsdp/...` starts with "aws", so we use `/gitlab/awsdp/runner-token`.
- **A mounted data disk can get stuck "busy" when detached from a running server.** The attachment now has `stop_instance_before_detaching = true`; for older states, stop the server yourself before a replace or destroy (as above).
- **`${PWD}` is the current folder.** In a new window at `C:\Users\...`, Docker mounts the wrong folder and says `the playbook ... could not be found`. Always `cd D:\Projects\aws-devops-platform` first.
- **`sudo` in PowerShell**: that command belongs on the server. Start the session first (`aws ssm start-session --target $gitlab`).
- **GitLab warns that `gitlab.rb` and `gitlab-secrets.json` are not in its backup.** That's expected: `gitlab-backup.yml` backs them up separately into `config/`.
