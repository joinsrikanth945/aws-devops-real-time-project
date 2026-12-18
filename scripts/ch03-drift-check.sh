#!/usr/bin/env bash
# Chapter 3, drift demo: find what was changed by hand outside CloudFormation.
# Demo: in the S3 console, open the lab artifacts bucket -> Management -> edit the lifecycle rule
# (change 30 days to 5), save, then run this script.
#   ./scripts/ch03-drift-check.sh
set -euo pipefail

PROJECT="${PROJECT:-awsdp}"
REGION="${AWS_REGION:-eu-north-1}"
STACK="${PROJECT}-bootstrap"

ID="$(aws cloudformation detect-stack-drift --region "$REGION" --stack-name "$STACK" --query StackDriftDetectionId --output text)"
echo "Drift detection started..."
while true; do
  STATUS="$(aws cloudformation describe-stack-drift-detection-status --region "$REGION" \
    --stack-drift-detection-id "$ID" --query DetectionStatus --output text)"
  [[ "$STATUS" == "DETECTION_IN_PROGRESS" ]] || break
  sleep 3
done

aws cloudformation describe-stack-drift-detection-status --region "$REGION" \
  --stack-drift-detection-id "$ID" --query "[StackDriftStatus,DriftedStackResourceCount]" --output text

aws cloudformation describe-stack-resource-drifts --region "$REGION" --stack-name "$STACK" \
  --stack-resource-drift-status-filters MODIFIED DELETED \
  --query "StackResourceDrifts[].{Resource:LogicalResourceId,Status:StackResourceDriftStatus,Changed:PropertyDifferences[].PropertyPath}" \
  --output json

echo "Fix: undo the console edit so the bucket matches the template again, then run this script once more."
echo "Re-deploying an unchanged template does NOT repair drift: CloudFormation only acts on template changes."
echo "The template is the source of truth; hand edits are the problem this chapter is about."
