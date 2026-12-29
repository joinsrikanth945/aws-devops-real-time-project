# Chapter 13: Static site with CloudFormation

Goal: TaskFlow's web page on the internet the safe way: a **private S3 bucket**, served only through **CloudFront** (HTTPS,
cached close to the visitor), built with **CloudFormation**. Before anyone deploys, the pipeline checks the template twice:
**cfn-lint** (is it valid?) and **cfn-guard** (does it follow the team's rules?).
Region: **eu-north-1 (Stockholm)**. Shell: **PowerShell** (Windows).

## Words you'll need
| Word | Plain meaning |
|---|---|
| CloudFront | AWS's content delivery network: copies of the site at edge locations close to visitors, HTTPS included |
| Origin Access Control (OAC) | CloudFront signs its requests, and the bucket lets in only that signature |
| cfn-lint | checks a template against CloudFormation's own rules: typos, wrong properties |
| cfn-guard | checks a template against your team's rules (policy as code) |
| Stack | everything one template created, managed together |

## The files
```
cloudformation\static-site.yaml          bucket (private, encrypted), OAC, distribution (HTTPS only), bucket policy
cloudformation\rules\static-site.guard   four rules: no public bucket, encryption, HTTPS only, OAC
.gitlab-ci.yml                           job cfn-checks (stage quality): runs when cloudformation/ changes
frontend\                                index.html, app.js, styles.css: the page that's published
```

## 1. Checks in the pipeline
Push the files on a branch and open a merge request. Job `cfn-checks`: `cfn-lint` silent (no findings), then
`cfn-guard ... Status = PASS` with all four rules `PASS`. Merge.

## 2. Deploy the stack
```powershell
aws cloudformation deploy --template-file cloudformation/static-site.yaml --stack-name awsdp-static-site
aws cloudformation describe-stacks --stack-name awsdp-static-site --query "Stacks[0].Outputs" --output table --color off
```
CloudFront takes about 5 minutes. Console: CloudFormation -> awsdp-static-site -> Events / Resources / Outputs.

## 3. Publish the page
```powershell
$bucket = aws cloudformation describe-stacks --stack-name awsdp-static-site --query "Stacks[0].Outputs[?OutputKey=='BucketName'].OutputValue" --output text
aws s3 sync frontend s3://$bucket
```
Open `SiteUrl`. Try `http://` -> redirected to `https://`. Try the bucket directly -> `AccessDenied`.
The task list stays empty for now: the API is published in chapter 14.

## 4. Break a rule on purpose
On a new branch, set `ViewerProtocolPolicy: allow-all`, push, open a merge request: `cfn-checks` fails with
`cloudfront_https_only FAIL - CloudFront must redirect HTTP to HTTPS`. Close the merge request without merging.

## Clean up (end of the series)
```powershell
aws s3 rm s3://$bucket --recursive
aws cloudformation delete-stack --stack-name awsdp-static-site
```
