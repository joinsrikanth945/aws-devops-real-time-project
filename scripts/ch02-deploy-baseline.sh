#!/usr/bin/env bash
# Chapter 2: deploy the account baseline stack (CloudTrail, AWS Config), then the monthly budget (AWS CLI).
#   ./scripts/ch02-deploy-baseline.sh you@example.com [monthly-budget-usd]
# Needs: AWS CLI v2.32+, signed in with `aws login --profile awsdp` (no access keys).
# Region: AWS_REGION if set, otherwise the profile's region (eu-north-1 for this series).
# Classic accounts that want every Region recorded: MULTI_REGION_TRAIL=true ./scripts/ch02-deploy-baseline.sh ...
set -euo pipefail

EMAIL="${1:?usage: $0 <alert-email> [monthly-budget-usd]}"
BUDGET="${2:-30}"
PROJECT="${PROJECT:-awsdp}"
REGION="${AWS_REGION:-$(aws configure get region 2>/dev/null || true)}"
REGION="${REGION:-eu-north-1}"
MULTI_REGION="${MULTI_REGION_TRAIL:-false}"
STACK="${PROJECT}-account-baseline"
HERE="$(cd "$(dirname "$0")/.." && pwd)"

echo "Account: $(aws sts get-caller-identity --query Account --output text | sed 's/^\(....\).*/\1********/')  Region: $REGION"

aws cloudformation validate-template \
  --region "$REGION" \
  --template-body "file://$HERE/cloudformation/account-baseline.yaml" >/dev/null
echo "Template is valid."

aws cloudformation deploy \
  --region "$REGION" \
  --stack-name "$STACK" \
  --template-file "$HERE/cloudformation/account-baseline.yaml" \
  --capabilities CAPABILITY_NAMED_IAM \
  --parameter-overrides "Project=$PROJECT" "MultiRegionTrail=$MULTI_REGION" \
  --tags "Project=$PROJECT" "Chapter=02" \
  --no-fail-on-empty-changeset

aws cloudformation describe-stacks \
  --region "$REGION" \
  --stack-name "$STACK" \
  --query "Stacks[0].Outputs[].[OutputKey,OutputValue]" \
  --output table

# Monthly budget: created with the CLI (CloudFormation's budget type isn't offered in every Region).
ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
NAME="${PROJECT}-monthly"
if [ "$(aws budgets describe-budgets --account-id "$ACCOUNT" --query "Budgets[?BudgetName=='$NAME'].BudgetName" --output text 2>/dev/null)" = "$NAME" ]; then
  echo "Budget $NAME already exists."
else
  SUB='"Subscribers":[{"SubscriptionType":"EMAIL","Address":"'"$EMAIL"'"}]'
  NOTES="[{\"Notification\":{\"NotificationType\":\"ACTUAL\",\"ComparisonOperator\":\"GREATER_THAN\",\"Threshold\":50,\"ThresholdType\":\"PERCENTAGE\"},$SUB},{\"Notification\":{\"NotificationType\":\"ACTUAL\",\"ComparisonOperator\":\"GREATER_THAN\",\"Threshold\":80,\"ThresholdType\":\"PERCENTAGE\"},$SUB},{\"Notification\":{\"NotificationType\":\"FORECASTED\",\"ComparisonOperator\":\"GREATER_THAN\",\"Threshold\":100,\"ThresholdType\":\"PERCENTAGE\"},$SUB}]"
  aws budgets create-budget --account-id "$ACCOUNT" \
    --budget '{"BudgetName":"'"$NAME"'","BudgetLimit":{"Amount":"'"$BUDGET"'","Unit":"USD"},"TimeUnit":"MONTHLY","BudgetType":"COST"}' \
    --notifications-with-subscribers "$NOTES"
  echo "Budget $NAME created: $BUDGET USD a month."
fi
