# Chapter 3 lab: network as code. One step per run, a clean screen for each screenshot.
#   cd D:\Projects\aws-devops-platform
#   .\scripts\ch03-lab.ps1 -Step 1
# Steps: 1 bootstrap stack | 2 change set | 3 drift | 4 terraform plan | 5 terraform apply | 6 VPC console | 7 destroy
# Account numbers, emails and IP addresses are hidden in the output.
param(
    [Parameter(Mandatory = $true)][ValidateRange(1, 7)][int]$Step,
    [string]$AwsProfile = "awsdp",
    [string]$Region = "eu-north-1",
    [string]$Project = "awsdp"
)
$ErrorActionPreference = "Continue"
$Root = Split-Path $PSScriptRoot -Parent
$Stack = "$Project-bootstrap"
$TfDir = Join-Path $Root "terraform\envs\lab"
if (-not (Get-Command aws -ErrorAction SilentlyContinue)) { $env:Path += ";C:\Program Files\Amazon\AWSCLIV2" }
$env:AWS_PROFILE = $AwsProfile
$env:AWS_REGION = $Region
Set-Location $Root

function Hide-Private([string]$text) {
    $text = $text -replace '\b\d{12}\b', 'xxxxxxxxxxxx'
    $text = $text -replace '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}', 'you@example.com'
    $text = $text -replace '\b\d{1,3}(\.\d{1,3}){3}\b(?!/)', 'x.x.x.x'     # keeps CIDR ranges like 10.20.0.0/16
    return $text
}
function Show-Title([string]$title) {
    Clear-Host
    Write-Host ""
    Write-Host ("  Chapter 3  |  Step {0}: {1}" -f $Step, $title) -ForegroundColor Cyan
    Write-Host ("  " + ("-" * 70)) -ForegroundColor DarkGray
    Write-Host ""
}
function Run([string]$cmd, [string]$keep) {
    Write-Host ("PS> " + (Hide-Private $cmd)) -ForegroundColor Yellow
    $out = Invoke-Expression ($cmd + " 2>&1") | Out-String
    if ($keep) { $out = ($out -split "`r?`n" | Where-Object { $_ -match $keep }) -join "`n" }
    Write-Host (Hide-Private $out).TrimEnd()
    Write-Host ""
    return
}
function Done([string]$shot) {
    Write-Host ""
    if ($shot) {
        Write-Host ("  [screenshot] Take a screenshot of this window and send it to Claude  ->  {0}" -f $shot) -ForegroundColor Green
    }
    Write-Host ("  Step {0} finished." -f $Step) -ForegroundColor Green
}
function Pause-For([string]$text) {
    Write-Host ""
    Write-Host ("  " + $text) -ForegroundColor Green
    [void](Read-Host "  Press Enter when done")
}

$account = aws sts get-caller-identity --query Account --output text 2>$null
if (-not $account) { Write-Host "Not signed in. Run: aws login --profile $AwsProfile" -ForegroundColor Red; exit 1 }
$artifacts = "$Project-lab-artifacts-$account-$Region"

switch ($Step) {
1 {
    Show-Title "Bootstrap stack: the bucket for Terraform's state"
    Write-Host "  Deploying (1-2 minutes)..." -ForegroundColor DarkGray
    Run "aws cloudformation deploy --stack-name $Stack --template-file $Root\cloudformation\bootstrap.yaml --parameter-overrides Project=$Project --tags Project=$Project Chapter=03 --no-fail-on-empty-changeset"
    Run "aws cloudformation set-stack-policy --stack-name $Stack --stack-policy-body file://$Root\cloudformation\policies\bootstrap-stack-policy.json"
    Write-Host "  Stack policy: the state bucket can never be replaced or deleted by an update." -ForegroundColor DarkGray
    Run "aws cloudformation update-termination-protection --stack-name $Stack --enable-termination-protection --query StackId --output text"
    Write-Host "  Termination protection: on." -ForegroundColor DarkGray
    Write-Host ""
    Run "aws cloudformation describe-stacks --stack-name $Stack --query 'Stacks[0].Outputs[].[OutputKey,OutputValue]' --output table"
    $bucket = aws cloudformation describe-stacks --stack-name $Stack --query "Stacks[0].Outputs[?OutputKey=='TfStateBucketName'].OutputValue" --output text
    $hcl = "# Written by scripts/ch03-lab.ps1 from the $Stack stack outputs. Not committed (see .gitignore).`n" +
           "bucket       = `"$bucket`"`nkey          = `"lab/terraform.tfstate`"`nregion       = `"$Region`"`n" +
           "encrypt      = true`nuse_lockfile = true`n"
    [System.IO.File]::WriteAllText((Join-Path $TfDir "backend.hcl"), $hcl, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "  Wrote terraform\envs\lab\backend.hcl (Terraform's state settings, from the stack outputs)." -ForegroundColor DarkGray
    Done "03-bootstrap.png"
}
2 {
    Show-Title "Change set: preview a change before it happens"
    $cs = "retention-14-days-" + (Get-Date -Format "HHmmss")
    Write-Host "  The change: keep lab artifacts 14 days instead of 30." -ForegroundColor DarkGray
    Run "aws cloudformation create-change-set --stack-name $Stack --change-set-name $cs --template-body file://$Root\cloudformation\bootstrap.yaml --parameters 'ParameterKey=Project,UsePreviousValue=true' 'ParameterKey=ArtifactRetentionDays,ParameterValue=14' --query Id --output text"
    aws cloudformation wait change-set-create-complete --stack-name $Stack --change-set-name $cs
    Write-Host "  What would change:" -ForegroundColor DarkGray
    Run "aws cloudformation describe-change-set --stack-name $Stack --change-set-name $cs --query 'Changes[].ResourceChange.[Action,LogicalResourceId,Replacement]' --output table"
    Write-Host "  Decision: we keep 30 days, so we throw the change set away. Nothing changes." -ForegroundColor DarkGray
    Run "aws cloudformation delete-change-set --stack-name $Stack --change-set-name $cs"
    Write-Host "  Change set deleted. Nothing changed." -ForegroundColor DarkGray
    Done "03-change-set.png"
}
3 {
    Show-Title "Drift: catch a change made by hand"
    Start-Process "https://s3.console.aws.amazon.com/s3/buckets/$artifacts`?region=$Region&tab=management"
    Write-Host "  The S3 console opens on the lab artifacts bucket, Management tab." -ForegroundColor DarkGray
    Write-Host "  1. Lifecycle rules: select 'expire-lab-files', click Edit." -ForegroundColor DarkGray
    Write-Host "  2. 'Days after object creation': change 30 to 5. Click Save changes." -ForegroundColor DarkGray
    Write-Host "  3. Take a screenshot of the edited rule and send it to Claude (03-console-lifecycle-edit.png)." -ForegroundColor DarkGray
    Pause-For "Edit done and screenshot taken?"
    Show-Title "Drift: catch a change made by hand"
    $id = aws cloudformation detect-stack-drift --stack-name $Stack --query StackDriftDetectionId --output text
    Write-Host ("PS> aws cloudformation detect-stack-drift --stack-name " + $Stack) -ForegroundColor Yellow
    do { Start-Sleep 3; $st = aws cloudformation describe-stack-drift-detection-status --stack-drift-detection-id $id --query DetectionStatus --output text } while ($st -eq "DETECTION_IN_PROGRESS")
    Run "aws cloudformation describe-stack-drift-detection-status --stack-drift-detection-id $id --query '[StackDriftStatus,DriftedStackResourceCount]' --output table"
    Run "aws cloudformation describe-stack-resource-drifts --stack-name $Stack --stack-resource-drift-status-filters MODIFIED DELETED --query 'StackResourceDrifts[].PropertyDifferences[].[PropertyPath,ExpectedValue,ActualValue]' --output table"
    Write-Host "  [screenshot] Take a screenshot of this window and send it to Claude  ->  03-drift-detected.png" -ForegroundColor Green
    Pause-For "Now undo it in the S3 console: change 5 back to 30, Save changes."
    Show-Title "Drift: back in sync"
    $id = aws cloudformation detect-stack-drift --stack-name $Stack --query StackDriftDetectionId --output text
    Write-Host ("PS> aws cloudformation detect-stack-drift --stack-name " + $Stack) -ForegroundColor Yellow
    do { Start-Sleep 3; $st = aws cloudformation describe-stack-drift-detection-status --stack-drift-detection-id $id --query DetectionStatus --output text } while ($st -eq "DETECTION_IN_PROGRESS")
    Run "aws cloudformation describe-stack-drift-detection-status --stack-drift-detection-id $id --query '[StackDriftStatus,DriftedStackResourceCount]' --output table"
    Done "03-drift-in-sync.png"
}
4 {
    Show-Title "Terraform: init and plan"
    Set-Location $TfDir
    if (-not (Test-Path "terraform.tfvars")) { Copy-Item "terraform.tfvars.example" "terraform.tfvars" }
    Run "terraform init -backend-config=backend.hcl -input=false -no-color" "Initializ|Successfully|backend|provider|Error|error"
    Run "terraform validate -no-color"
    Run "terraform plan -out=tfplan -input=false -no-color" "^\s+# |^Plan:|Error|error"
    Done "03-terraform-plan.png"
}
5 {
    Show-Title "Terraform: apply"
    Set-Location $TfDir
    Write-Host "  Building the network (1-3 minutes)..." -ForegroundColor DarkGray
    Run "terraform apply -input=false -no-color tfplan" "Apply complete|Error|error"
    Run "terraform output -no-color"
    Done "03-terraform-apply.png"
}
6 {
    Show-Title "The network in the console"
    Start-Process "https://$Region.console.aws.amazon.com/vpcconsole/home?region=$Region#vpcs:"
    Write-Host "  The VPC console opens. Click the VPC named '$Project-lab', then the 'Resource map' tab." -ForegroundColor DarkGray
    Write-Host "  Take a screenshot of the resource map (below the address bar) and send it to Claude -> 03-vpc-console.png" -ForegroundColor Green
    Done ""
}
7 {
    Show-Title "End of session: destroy the network"
    Set-Location $TfDir
    Write-Host "  Removing the network (1-3 minutes). The bootstrap stack stays." -ForegroundColor DarkGray
    Run "terraform destroy -auto-approve -input=false -no-color" "Destroy complete|Error|error"
    Done ""
}
}
Set-Location $Root
