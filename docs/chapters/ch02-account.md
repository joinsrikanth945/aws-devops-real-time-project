# Chapter 2: An account you can trust

Goal: an AWS account that is locked down, audited and on a budget *before* anything else is built.
Cost: well under $1. Works on the **Free plan**.

This guide is for accounts created with **AWS's new sign-up** (you sign in with an existing Google/Amazon/GitHub
login, the console shows a project such as "Proof of Concept", and the account has one home Region).
Classic accounts: see the note at the end.

Series Region: **Europe (Stockholm) eu-north-1** (the home Region of the series account).

## Part 1: secure your sign-in (5 min)
Your existing login is now the key to the AWS account. Turn on **2-step verification** for it:
- Google: myaccount.google.com -> Security -> 2-Step Verification -> on
- Amazon: amazon.com -> Account -> Login & security -> 2-Step Verification -> on

📸 `02-login-2sv.png`: the security page showing 2-Step Verification **on**. Blur the email.

## Part 2: the console (2 min)
Sign in at https://console.aws.amazon.com/ with that login. You land on **Console Home | <your project>**.

📸 `02-console-home.png`: Console Home with the project name and Region visible. Blur the account number
(it appears in the address bar and the account menu).

## Part 3: the CLI without access keys (5 min)
Needs AWS CLI **2.32 or newer** (`aws --version`). In PowerShell:
```powershell
aws login --profile awsdp           # Region if asked: eu-north-1; the browser opens, approve
aws configure set region eu-north-1 --profile awsdp
$env:AWS_PROFILE = "awsdp"
aws sts get-caller-identity          # shows the account and the session role
```
Credentials are short-lived and refresh by themselves. If a command later says the session expired, run
`aws login --profile awsdp` again. There is no access key anywhere.

🎥 Optional clip: `aws login` opening the browser, approving, then `aws sts get-caller-identity` (blur the account number).

## Part 4: the baseline as code (10 min)
```powershell
cd D:\Projects\aws-devops-platform
.\scripts\ch02-deploy-baseline.ps1 -Email you@example.com -Budget 30
```
(Git Bash alternative: `bash scripts/ch02-deploy-baseline.sh you@example.com 30`.)

If PowerShell refuses to run scripts, allow local scripts for your user once:
`Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`

The stack `awsdp-account-baseline` creates:

| Resource | Why |
|---|---|
| Logs bucket (encrypted, versioned, private, TLS only, 90-day expiry) | One place for audit files |
| CloudTrail: this Region + global services (IAM), log file validation | Who did what, and proof the files weren't changed |
| AWS Config recorder (S3 buckets, security groups, EC2, RDS only) | History of how resources change, cheaply |
| Config rules: public S3, unencrypted S3, open SSH, missing `Project` tag, CloudTrail enabled | Continuous checks |
| Monthly budget (created by the script with the AWS CLI): email at 50% and 80% actual, 100% forecast | No surprise bills |

📸 `02-stack-complete.png`: CloudFormation -> `awsdp-account-baseline` -> **Resources** tab, all CREATE_COMPLETE.

## Part 5: check it worked (15 min, mostly waiting)
- CloudTrail -> **Event history** -> filter Event name = `CreateStack`.
  📸 `02-cloudtrail-createstack.png` (blur the account number and IP addresses).
- Config -> **Rules**. Results can take 10-15 minutes; refresh. `awsdp-cloudtrail-enabled` should be **Compliant**.
  📸 `02-config-rules.png`.

## If something is blocked
New-sign-up accounts on the Free plan don't offer every service. If the deploy fails with
"not authorized" / "explicit deny" / "not available on your plan", copy the error (or the stack's **Events** tab)
and stop there: the fix is usually one setting in the template.

## Classic AWS accounts
Root user: assign MFA (Security credentials -> Assign MFA device) and stop using root. For people, use IAM Identity
Center. To record every Region: `.\scripts\ch02-deploy-baseline.ps1 -Email ... -MultiRegionTrail true`.
