# Chapter 2: deploy the account baseline stack (CloudTrail, AWS Config), then the monthly budget. PowerShell version.
#   .\scripts\ch02-deploy-baseline.ps1 -Email you@example.com [-Budget 30]
# Needs: AWS CLI v2.32+, signed in with `aws login --profile awsdp` and $env:AWS_PROFILE = "awsdp".
# Region: $env:AWS_REGION if set, otherwise the profile's region (eu-north-1 for this series).
param(
    [Parameter(Mandatory = $true)][string]$Email,
    [int]$Budget = 30,
    [string]$Project = "awsdp",
    [ValidateSet("true", "false")][string]$MultiRegionTrail = "false"
)
$ErrorActionPreference = "Stop"

$Region = $env:AWS_REGION
if (-not $Region) { $Region = (aws configure get region 2>$null) }
if (-not $Region) { $Region = "eu-north-1" }
$Stack = "$Project-account-baseline"
$Template = Join-Path (Split-Path $PSScriptRoot -Parent) "cloudformation\account-baseline.yaml"

$account = aws sts get-caller-identity --query Account --output text
if ($LASTEXITCODE -ne 0) { throw "Not signed in. Run: aws login --profile awsdp" }
Write-Host ("Account: {0}********  Region: {1}" -f $account.Substring(0, 4), $Region)

aws cloudformation validate-template --region $Region --template-body "file://$Template" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Template validation failed." }
Write-Host "Template is valid."

aws cloudformation deploy `
  --region $Region `
  --stack-name $Stack `
  --template-file $Template `
  --capabilities CAPABILITY_NAMED_IAM `
  --parameter-overrides "Project=$Project" "MultiRegionTrail=$MultiRegionTrail" `
  --tags "Project=$Project" "Chapter=02" `
  --no-fail-on-empty-changeset
if ($LASTEXITCODE -ne 0) { throw "Deploy failed. See the error above, or the stack's Events tab in the CloudFormation console." }

aws cloudformation describe-stacks --region $Region --stack-name $Stack `
  --query "Stacks[0].Outputs[].[OutputKey,OutputValue]" --output table

& (Join-Path $PSScriptRoot "ch02-budget.ps1") -Email $Email -Budget $Budget -Project $Project
