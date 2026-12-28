# AWS DevOps Real-Time Project

Source code for the **SreeKode Labs** YouTube series *AWS DevOps Real-Time Project: Zero to Production*: one small app
(**TaskFlow**, Spring Boot) and the complete AWS platform around it, built chapter by chapter the way a real team
would: infrastructure as code, a self-managed GitLab, a secure pipeline, EKS with GitOps, monitoring and operations.

**Watch the series:** [YouTube playlist](https://youtube.com/playlist?list=PLfUROOHh2ZYo). New here? Start with [Chapter 0: Start here](https://youtu.be/EHWja9M11k0).

> Lab code for learning. Use your **own** AWS account made for this series, and destroy what you build.
> Nothing here is meant to be run against a production account.

## How to follow along

1. **Watch the chapter** (links below).
2. **Read the chapter guide** in [`docs/chapters/`](docs/chapters): it lists every command in order, what it does,
   what you should see, and the mistakes we hit while recording.
3. **Get the code as it was at the end of that chapter** with its Git tag:
   ```bash
   git clone https://github.com/joinsrikanth945/aws-devops-real-time-project.git
   cd aws-devops-real-time-project
   git checkout ch03-network        # the tag of the chapter you're on
   ```
   A tag is a bookmark on one moment in the project's history. Later chapters change files, so the tag gives you
   exactly the code the video shows. `git checkout main` takes you back to the latest version.
4. **Type the commands yourself.** You learn far more than by running a script.

## Chapters

| # | Chapter | Video | Guide | Tag | Code |
|---|---|---|---|---|---|
| 0 | Start here | [watch](https://youtu.be/EHWja9M11k0) | (video only) | - | - |
| 1 | The map | [watch](https://youtu.be/79ff1srxSKo) | (video only) | `ch01-the-map` | - |
| 2 | An account you can trust | [watch](https://youtu.be/VAWfNSB60-w) | [ch02-account](docs/chapters/ch02-account.md) | `ch02-account` | `cloudformation/account-baseline.yaml`, `scripts/ch02-*` |
| 3 | Network as code | [out now](https://www.youtube.com/playlist?list=PLfUROOHh2ZYo) | [ch03-network](docs/chapters/ch03-network.md) | `ch03-network` | `cloudformation/bootstrap.yaml`, `terraform/` |
| 4 | The app | [28 Dec](https://www.youtube.com/playlist?list=PLfUROOHh2ZYo) | [ch04-app](docs/chapters/ch04-app.md) | `ch04-app` | `app/`, `frontend/`, `local-lab/` |
| 5 | Our own GitLab server | [29 Dec](https://www.youtube.com/playlist?list=PLfUROOHh2ZYo) | [ch05-gitlab](docs/chapters/ch05-gitlab.md) | `ch05-gitlab` | `terraform/modules/gitlab-server/`, `ansible/` |
| 6 | Gitaly, backups and central runners | [30 Dec](https://www.youtube.com/playlist?list=PLfUROOHh2ZYo) | [ch06-gitaly-backups-runners](docs/chapters/ch06-gitaly-backups-runners.md) | `ch06-gitaly-backups-runners` | `terraform/modules/gitlab-runner/`, `ansible/gitlab-*.yml`, `ansible/runner.yml` |
| 7 | The first pipeline | [31 Dec](https://www.youtube.com/playlist?list=PLfUROOHh2ZYo) | [ch07-the-first-pipeline](docs/chapters/ch07-the-first-pipeline.md) | `ch07-the-first-pipeline` | `.gitlab-ci.yml`, `ci/templates/` |
| 8 | Artifacts and secrets | [1 Jan](https://www.youtube.com/playlist?list=PLfUROOHh2ZYo) | [ch08-artifacts-and-secrets](docs/chapters/ch08-artifacts-and-secrets.md) | `ch08-artifacts-and-secrets` | `terraform/modules/tools-server/`, `ansible/tools.yml`, `app/Dockerfile.ci` |
| 9 | Quality and security gates | [2 Jan](https://www.youtube.com/playlist?list=PLfUROOHh2ZYo) | [ch09-quality-and-security-gates](docs/chapters/ch09-quality-and-security-gates.md) | `ch09-quality-and-security-gates` | `ansible/quality.yml`, `.gitlab-ci.yml` (sonar, trivy) |
| 10 | The database | coming soon | [ch10-the-database](docs/chapters/ch10-the-database.md) | `ch10-the-database` | `terraform/modules/database/`, `app/src/main/resources/db/migration/`, `.gitlab-ci.yml` (migrate) |
| 11 | EKS with Terraform | coming soon | [ch11-eks-with-terraform](docs/chapters/ch11-eks-with-terraform.md) | `ch11-eks-with-terraform` | `terraform/modules/eks/`, `k8s/` |
| 12 | GitOps with Flux | | | | |
| 13 | Static site with CloudFormation | | | | cfn-lint, cfn-guard |
| 14 | DAST, QA and performance | | | | ZAP, AppScan trial, k6 |
| 15 | Watching it run | | | | monitoring |
| 16 | Operations day | | | | runbooks, clean-up |

Code for a chapter is added here once that chapter has been run end to end and recorded.

## What you need

| Tool | For | From chapter |
|---|---|---|
| An AWS account (new, just for this series) | everything on AWS | 2 |
| AWS CLI v2, version **2.32 or newer** (for `aws login`) | AWS from the command line | 2 |
| Terraform 1.10 or newer | infrastructure as code | 3 |
| Docker Desktop | the app and the local lab | 4 |
| Git and an editor (PyCharm, VS Code, ...) | everything | 1 |

The commands in the guides are written for **PowerShell on Windows**. On macOS or Linux they work the same,
apart from a few quoting details that the guides point out.

## Conventions used in every chapter

- **Region:** `eu-north-1` (Stockholm). Use your own home region if it's different, and change it in
  `terraform/envs/lab/terraform.tfvars`.
- **Project name and tag:** `awsdp`. Every resource carries `Project = awsdp`.
- **Sign-in:** `aws login --profile awsdp`. Short-lived credentials, **no access keys** anywhere.
- **Never commit** `backend.hcl`, `terraform.tfvars`, `*.tfstate` or `tfplan`. They're in `.gitignore` because
  they contain your account number or your settings.

## Cost rules

- The NAT gateway stays off (`enable_nat = false`) unless a chapter needs it.
- `terraform destroy` at the end of every session. The small bootstrap stack from chapter 3 stays; chapter 16
  removes everything.
- Chapter 2 sets a monthly budget with email alerts. Keep it.

## Licence

[MIT](LICENSE): use, change and share the code freely. No warranty.
