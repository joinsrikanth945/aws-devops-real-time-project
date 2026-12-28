# Chapter 5: Our own GitLab server

Goal: Terraform builds a GitLab server in a private subnet (no public IP, no inbound rules, not even SSH),
Ansible installs GitLab through AWS Systems Manager, and port forwarding opens it in your browser.
Region: **eu-north-1 (Stockholm)**. Cost: about **$0.15 an hour** (m7i-flex.large + NAT gateway). Destroy at the end.
Shell: **PowerShell** (Windows). Run every command yourself, in order.
Before you start: Chapter 3's bootstrap stack exists, and **Docker Desktop** is running.

## Words you'll need
| Word | Plain meaning |
|---|---|
| Self-managed GitLab | GitLab you run on your own server, inside your own network |
| Session Manager (SSM) | a shell on a server through AWS itself: no SSH keys, no open ports (the staff entrance with a badge) |
| SSM agent | a small program on the server that calls out to AWS: nothing connects in |
| IAM role / instance profile | the badge the server wears, so it can talk to AWS without passwords |
| Ansible | sets up servers from a written description (a playbook) |
| Dynamic inventory | Ansible asks AWS which servers exist, by tag, instead of a list of IP addresses |
| Idempotent | run it twice: the second run changes nothing |
| Port forwarding | connects a port on your computer to a port on the server, through Session Manager |

## The files
```
terraform\modules\gitlab-server\     the server: AMI lookup, IAM role (SSM only), security group (egress only), EC2 instance
terraform\envs\lab\main.tf           module "gitlab_server" (enable_gitlab = true needs enable_nat = true)
ansible\Dockerfile                   the Ansible control node: Python, ansible-core, amazon.aws, session-manager-plugin
ansible\ansible.cfg                  inventory + settings
ansible\inventory\aws_ec2.yml        dynamic inventory: tag Project=awsdp, groups by tag Role
ansible\group_vars\all.yml           connection = amazon.aws.aws_ssm (files travel through the artifacts bucket)
ansible\gitlab.yml + roles\gitlab\   the playbook: swap, packages, GitLab repo, gitlab.rb template, install, health
```

## 0. Every new PowerShell window
```powershell
cd D:\Projects\aws-devops-platform
$env:AWS_PROFILE = "awsdp"
$env:AWS_REGION = "eu-north-1"
aws sts get-caller-identity --query Arn --output text   # signed in? if not: aws login --profile awsdp
```

## 1. Switch GitLab on and build it (Terraform)
In `terraform\envs\lab\terraform.tfvars` (your own file, not in Git):
```hcl
enable_nat    = true
enable_gitlab = true
```
```powershell
terraform -chdir=terraform/envs/lab init "-backend-config=backend.hcl"
terraform -chdir=terraform/envs/lab plan "-out=tfplan"
terraform -chdir=terraform/envs/lab apply "tfplan"
```
Expected: `Plan: 25 to add` (the network from chapter 3, the NAT gateway and the GitLab parts) -> `Apply complete! Resources: 25 added`.

## 2. Reach the server without SSH
```powershell
$gitlab = terraform -chdir=terraform/envs/lab output -raw gitlab_instance_id
aws ssm describe-instance-information --query "InstanceInformationList[].[InstanceId,PingStatus,PlatformName]" --output table --color off
aws ssm start-session --target $gitlab
```
Expected: `Online | Ubuntu` (wait 1-2 minutes after the apply). On the server (`$` prompt): `whoami` -> `ssm-user`, `free -h`, `df -h /`, then `exit`.

## 3. Ansible in a container
```powershell
docker build -t awsdp-ansible ansible
$env:ANSIBLE_SSM_BUCKET = terraform -chdir=terraform/envs/lab output -raw artifacts_bucket
docker run --rm -v "${PWD}\ansible:/ansible" -v "$env:USERPROFILE\.aws:/root/.aws" -w /ansible -e AWS_PROFILE -e AWS_REGION -e ANSIBLE_SSM_BUCKET awsdp-ansible ansible-inventory --graph
```
- `-v "$env:USERPROFILE\.aws:/root/.aws"` lets the container use your `aws login` (it renews the credentials itself; needs `botocore[crt]`, already in `requirements.txt`).
- Expected: `@gitlab:` with your instance ID under it.

## 4. The playbook, three times
```powershell
docker run --rm -v "${PWD}\ansible:/ansible" -v "$env:USERPROFILE\.aws:/root/.aws" -w /ansible -e AWS_PROFILE -e AWS_REGION -e ANSIBLE_SSM_BUCKET awsdp-ansible ansible-playbook gitlab.yml
```
- First run (about 15 minutes): `ok=20 changed=12 failed=0`.
- Run it again: it should say `changed=0`. Ours said `changed=1` the first time: a `creates:` check looked for the wrong file name, so the step ran again. We looked on the server, fixed one line, and the third run said `changed=0`.

## 5. GitLab in the browser
First root password (on the server, never screenshot or share it):
```powershell
aws ssm start-session --target $gitlab
```
```bash
sudo grep Password: /etc/gitlab/initial_root_password
clear
exit
```
Tunnel, in a **separate** window (keep it open):
```powershell
Invoke-Expression (terraform -chdir=terraform/envs/lab output -raw gitlab_tunnel_command)
```
Open http://localhost:8929, sign in as `root`, change the password right away (avatar -> Edit profile -> Password),
and turn off open sign-up (Admin -> Settings -> General -> Sign-up restrictions).

## 6. End of session
```powershell
terraform -chdir=terraform/envs/lab destroy      # type exactly: yes
```
Expected: `25 destroyed`. Check nothing is left:
```powershell
aws ec2 describe-instances --filters "Name=tag:Project,Values=awsdp" "Name=instance-state-name,Values=running,pending,stopped" --query "Reservations[].Instances[].InstanceId" --output text
aws ec2 describe-nat-gateways --filter "Name=state,Values=available,pending" --query "NatGateways[].NatGatewayId" --output text
```
Both should print nothing.

## Pitfalls we hit
- **Pasting a YAML or Bash line into PowerShell.** Code blocks marked `powershell` run on your PC, `bash` runs on the server, `yaml`/`hcl` are for reading or editing files.
- **`winget` not found** in some PowerShell windows: `Set-Alias winget "$env:LOCALAPPDATA\Microsoft\WindowsApps\winget.exe"`.
- **"Credentials were refreshed, but the refreshed credentials are still expired"**: old `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` / `AWS_SESSION_TOKEN` variables in the window win over `aws login`. Remove them:
  `Remove-Item env:AWS_ACCESS_KEY_ID, env:AWS_SECRET_ACCESS_KEY, env:AWS_SESSION_TOKEN, env:AWS_CREDENTIAL_EXPIRATION`
- **Clicking inside a PowerShell window pauses it** ("Select" in the title). Press Esc, or turn off QuickEdit Mode (title bar -> Properties).
- **A stray `+` or `>>` when pasting** breaks the line: paste one command at a time.
- **`failed to connect to the docker API ... dockerDesktopLinuxEngine`**: Docker Desktop isn't running. Start it, wait until it says "Engine running", check with `docker version`.
- **`Failed to get bucket region ... Invalid bucket name ""`**: `$env:ANSIBLE_SSM_BUCKET` is empty, usually because it's a new PowerShell window. Set it again (step 0) and check it with `$env:ANSIBLE_SSM_BUCKET` before running the playbook.
- **No "Sign-up restrictions" in Admin -> Settings -> General**: newer GitLab calls it **New user account restrictions**; untick **Allow new user accounts**.
