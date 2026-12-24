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
Every command is typed by hand, so you see each step. First look at the template:
```powershell
cd D:\Projects\aws-devops-platform
notepad cloudformation\account-baseline.yaml      # read it, close without saving
```

If PowerShell ever says *"running scripts is disabled on this system"*, allow local scripts for your user once:
```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned   # answer Y
Get-ExecutionPolicy                                   # RemoteSigned
```

Check the template, deploy it, and look at the outputs:
```powershell
aws cloudformation validate-template --template-body file://cloudformation/account-baseline.yaml --query Description --output text

aws cloudformation deploy --stack-name awsdp-account-baseline --template-file cloudformation/account-baseline.yaml --capabilities CAPABILITY_NAMED_IAM --parameter-overrides Project=awsdp MultiRegionTrail=false --tags Project=awsdp Chapter=02
# 2-4 minutes -> "Successfully created/updated stack - awsdp-account-baseline"

aws cloudformation describe-stacks --stack-name awsdp-account-baseline --query "Stacks[0].Outputs[].[OutputKey,OutputValue]" --output table --color off
```
(`--color off` keeps tables readable in a blue PowerShell window.)

The stack `awsdp-account-baseline` creates:

| Resource | Why |
|---|---|
| Logs bucket (encrypted, versioned, private, HTTPS only, 90-day expiry) | One place for audit files |
| CloudTrail: this Region + global services (IAM), log file validation | Who did what, and proof the files weren't changed |
| AWS Config recorder (S3 buckets, security groups, EC2, RDS only) | History of how resources change, cheaply |
| Config rules: public S3, unencrypted S3, open SSH, missing `Project` tag, CloudTrail enabled | Continuous checks |

**The budget, by hand in the console:** search **Budgets** -> **Create budget** -> Customize -> Cost budget ->
name `awsdp-monthly`, Monthly, fixed **30 USD** -> **Configure alerts**: 50 % actual, 80 % actual,
100 % forecasted, your email -> Create. Open the budget's **Alerts** tab: **Alerts (3)**.
AWS sends a confirmation email to the address: click the link in it, or no alerts arrive.

(The script `scripts\ch02-deploy-baseline.ps1 -Email you@example.com -Budget 30` does all of the above in one go,
if you prefer.)

📸 `02-stack-complete.png`: CloudFormation -> `awsdp-account-baseline` -> **Resources** tab, all CREATE_COMPLETE.

## Part 5: check it worked (15 min, mostly waiting)
- **CloudFormation** -> `awsdp-account-baseline`: CREATE_COMPLETE; **Events** lists every resource.
- **S3** -> `awsdp-audit-logs-...`: Versioning **Enabled**; Permissions: Block all public access **On**;
  bucket policy `DenyInsecureTransport` (no access without HTTPS).
- **CloudTrail** -> Trails -> `awsdp-trail`: **Logging**, Multi-region trail **No** (new-sign-up accounts have one
  home Region), Log file validation **Enabled**.
- CloudTrail -> **Event history** -> filter **Event source** = `cloudformation.amazonaws.com`.
  `deploy` works with change sets, so look for **ExecuteChangeSet** (there is no CreateStack event).
  📸 `02-cloudtrail-deploy.png`.
- **Config** -> **Rules** (results after 10-15 minutes; refresh). Expect 3 compliant, and
  `awsdp-required-tags` **Noncompliant**: the account's *default security group*, created by AWS, has no
  `Project` tag. That's Config doing its job. `awsdp-cloudtrail-enabled` is a periodic check and may show `-` at first.
  📸 `02-config-rules.png`.

## If something is blocked
New-sign-up accounts on the Free plan don't offer every service. If the deploy fails with
"not authorized" / "explicit deny" / "not available on your plan", copy the error (or the stack's **Events** tab)
and stop there: the fix is usually one setting in the template.

## Classic AWS accounts
Root user: assign MFA (Security credentials -> Assign MFA device) and stop using root. For people, use IAM Identity
Center. To record every Region: `.\scripts\ch02-deploy-baseline.ps1 -Email ... -MultiRegionTrail true`.
