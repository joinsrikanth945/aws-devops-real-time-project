# Chapter 3: Network as code

Goal: CloudFormation builds the bootstrap (Terraform's state bucket), then Terraform builds the network,
reading the CloudFormation outputs. Two tools, one clear boundary.
Region: **eu-north-1 (Stockholm)**. Cost: a few cents, as long as `enable_nat` stays `false`. Destroy at the end.
Shell: **PowerShell** (Windows). Run every command yourself, in order.

## Words you'll need
| Word | Plain meaning |
|---|---|
| VPC | your own private network inside AWS (an office building) |
| Subnet | a section of that network. Public = reception, private = back offices |
| Availability zone | a separate data centre in the region (a wing of the building) |
| Terraform state | Terraform's notebook of what it built, kept in S3 |
| NAT gateway | lets private servers reach the internet, not the other way round (the mail room) |
| Change set | CloudFormation's preview of a change |
| Drift | the real resource no longer matches the template (someone changed it by hand) |

## The files
```
cloudformation\bootstrap.yaml                 the two buckets (state + lab artifacts)
cloudformation\policies\bootstrap-stack-policy.json   the lock on the state bucket
terraform\envs\lab\  terraform.tfvars, variables.tf, main.tf, outputs.tf, backend.hcl
terraform\modules\network\main.tf             the network pieces (VPC, subnets, gateway, routes, endpoint, flow logs)
```

## 0. Every new PowerShell window
```powershell
cd D:\Projects\aws-devops-platform
$env:AWS_PROFILE = "awsdp"
$env:AWS_REGION = "eu-north-1"
aws sts get-caller-identity --query Arn --output text   # signed in? if not: aws login --profile awsdp
```
Tip: add `--color off` to commands with `--output table` so the tables are readable.

## 1. Bootstrap stack (CloudFormation)
If the stack already exists (for example from the setup), `deploy` says "No changes to deploy": that's fine.
```powershell
aws cloudformation deploy --stack-name awsdp-bootstrap --template-file cloudformation\bootstrap.yaml --parameter-overrides Project=awsdp --tags Project=awsdp Chapter=03
aws cloudformation set-stack-policy --stack-name awsdp-bootstrap --stack-policy-body file://cloudformation/policies/bootstrap-stack-policy.json
aws cloudformation update-termination-protection --stack-name awsdp-bootstrap --enable-termination-protection
aws cloudformation describe-stacks --stack-name awsdp-bootstrap --query "Stacks[0].Outputs[].[OutputKey,OutputValue]" --output table --color off
```
Then write Terraform's backend settings from the outputs (the bucket name contains your account number, so it's never typed):
```powershell
$state = aws cloudformation describe-stacks --stack-name awsdp-bootstrap --query "Stacks[0].Outputs[?OutputKey=='TfStateBucketName'].OutputValue" --output text
@"
bucket       = "$state"
key          = "lab/terraform.tfstate"
region       = "eu-north-1"
encrypt      = true
use_lockfile = true
"@ | Out-File -Encoding ascii terraform\envs\lab\backend.hcl
```
(`scripts\ch03-lab.ps1 -Step 1` does the same in one go.)

## 2. Change set: preview before you change
```powershell
aws cloudformation create-change-set --stack-name awsdp-bootstrap --change-set-name retention-14 --template-body file://cloudformation/bootstrap.yaml --parameters "ParameterKey=Project,UsePreviousValue=true" "ParameterKey=ArtifactRetentionDays,ParameterValue=14"
aws cloudformation wait change-set-create-complete --stack-name awsdp-bootstrap --change-set-name retention-14
aws cloudformation describe-change-set --stack-name awsdp-bootstrap --change-set-name retention-14 --query "Changes[].ResourceChange.[Action,LogicalResourceId,Replacement]" --output table --color off
aws cloudformation delete-change-set --stack-name awsdp-bootstrap --change-set-name retention-14
```
Expected: `Modify ArtifactsBucket False` and `Modify ArtifactsBucketPolicy False` (changed in place). Deleting the change set changes nothing.

## 3. Drift: catch hand edits
1. S3 console -> `awsdp-lab-artifacts-...` -> **Management** -> lifecycle rule `expire-lab-files` -> Edit -> 30 to **5** -> **Save** (wait for the green banner).
2. Check the real value, then run drift detection:
```powershell
$bucket = aws cloudformation describe-stacks --stack-name awsdp-bootstrap --query "Stacks[0].Outputs[?OutputKey=='ArtifactsBucketName'].OutputValue" --output text
aws s3api get-bucket-lifecycle-configuration --bucket $bucket --query "Rules[].[ID,Expiration.Days]" --output table --color off
$id = aws cloudformation detect-stack-drift --stack-name awsdp-bootstrap --query StackDriftDetectionId --output text
# wait ~10 seconds
aws cloudformation describe-stack-drift-detection-status --stack-drift-detection-id $id --query "[DetectionStatus,StackDriftStatus,DriftedStackResourceCount]" --output table --color off
aws cloudformation describe-stack-resource-drifts --stack-name awsdp-bootstrap --stack-resource-drift-status-filters MODIFIED --query "StackResourceDrifts[].PropertyDifferences[].[PropertyPath,ExpectedValue,ActualValue]" --output table --color off
```
Expected: **DRIFTED**, `LifecycleConfiguration/Rules/0/ExpirationInDays  30  5`.
3. Undo in the console (5 back to 30, Save), then start a **new** check (`$id = ...detect-stack-drift...` again) -> **IN_SYNC, 0**.
   A drift result is a snapshot: re-reading an old `$id` shows the old answer.

## 4. The network (Terraform)
```powershell
cd terraform\envs\lab
Copy-Item terraform.tfvars.example terraform.tfvars      # first time only
# Chapter 3 builds only the network: in terraform.tfvars every enable_... setting must be false.
# Coming back from a later chapter? Set them to false first, or plan wants GitLab, the database and EKS too.
terraform init "-backend-config=backend.hcl"
terraform validate
terraform plan "-out=tfplan"
terraform apply "tfplan"
```
PowerShell quirk: options with `=` and a dot must be in quotes, or PowerShell splits them.
Expected: `Plan: 16 to add, 0 to change, 0 to destroy.` then `Apply complete! Resources: 16 added`.
Applying the same plan twice gives "Saved plan is stale": that's a safety check, not an error. `terraform plan` should now say "No changes".

Look (don't change): VPC console -> `awsdp-lab` -> **Resource map**.

## 5. End of session
```powershell
terraform destroy      # type exactly: yes
```
Expected: `Plan: 0 to add, 0 to change, 16 to destroy.` -> `Destroy complete! Resources: 16 destroyed.`
The bootstrap stack stays (cheap, later chapters need it). Rebuild any time with `terraform plan "-out=tfplan"` + `terraform apply "tfplan"`.
