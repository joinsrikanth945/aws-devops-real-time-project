#!/usr/bin/env bash
# Chapter 3, change set demo: preview a change before it happens, then decide.
#   ./scripts/ch03-change-set-demo.sh 14        # new artifact retention in days
set -euo pipefail

DAYS="${1:-14}"
PROJECT="${PROJECT:-awsdp}"
REGION="${AWS_REGION:-eu-north-1}"
STACK="${PROJECT}-bootstrap"
CS="retention-${DAYS}-days-$(date +%H%M%S)"
HERE="$(cd "$(dirname "$0")/.." && pwd)"

aws cloudformation create-change-set \
  --region "$REGION" \
  --stack-name "$STACK" \
  --change-set-name "$CS" \
  --template-body "file://$HERE/cloudformation/bootstrap.yaml" \
  --parameters "ParameterKey=Project,UsePreviousValue=true" "ParameterKey=ArtifactRetentionDays,ParameterValue=$DAYS" >/dev/null

aws cloudformation wait change-set-create-complete --region "$REGION" --stack-name "$STACK" --change-set-name "$CS"

echo "What would change:"
aws cloudformation describe-change-set \
  --region "$REGION" --stack-name "$STACK" --change-set-name "$CS" \
  --query "Changes[].ResourceChange.[Action,LogicalResourceId,Replacement]" --output table

read -r -p "Execute this change set? [y/N] " ok
if [[ "${ok:-n}" =~ ^[Yy]$ ]]; then
  aws cloudformation execute-change-set --region "$REGION" --stack-name "$STACK" --change-set-name "$CS"
  aws cloudformation wait stack-update-complete --region "$REGION" --stack-name "$STACK"
  echo "Updated."
else
  aws cloudformation delete-change-set --region "$REGION" --stack-name "$STACK" --change-set-name "$CS"
  echo "Change set deleted. Nothing changed."
fi
