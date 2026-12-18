#!/usr/bin/env bash
# Chapter 3, step 1: create the bootstrap stack, protect it with a stack policy,
# and write Terraform's backend config from the stack outputs.
#   ./scripts/ch03-bootstrap.sh
set -euo pipefail

PROJECT="${PROJECT:-awsdp}"
REGION="${AWS_REGION:-eu-north-1}"
STACK="${PROJECT}-bootstrap"
HERE="$(cd "$(dirname "$0")/.." && pwd)"

aws cloudformation deploy \
  --region "$REGION" \
  --stack-name "$STACK" \
  --template-file "$HERE/cloudformation/bootstrap.yaml" \
  --parameter-overrides "Project=$PROJECT" \
  --tags "Project=$PROJECT" "Chapter=03" \
  --no-fail-on-empty-changeset

# A stack policy stops any future update from replacing or deleting the state bucket.
aws cloudformation set-stack-policy \
  --region "$REGION" \
  --stack-name "$STACK" \
  --stack-policy-body "file://$HERE/cloudformation/policies/bootstrap-stack-policy.json"
echo "Stack policy applied: TfStateBucket can't be replaced or deleted by a stack update."

# Termination protection: the whole stack can't be deleted by accident.
aws cloudformation update-termination-protection \
  --region "$REGION" --stack-name "$STACK" --enable-termination-protection >/dev/null

BUCKET="$(aws cloudformation describe-stacks --region "$REGION" --stack-name "$STACK" \
  --query "Stacks[0].Outputs[?OutputKey=='TfStateBucketName'].OutputValue" --output text)"

cat > "$HERE/terraform/envs/lab/backend.hcl" <<EOF
# Written by scripts/ch03-bootstrap.sh from the ${STACK} stack outputs. Not committed (see .gitignore).
bucket       = "${BUCKET}"
key          = "lab/terraform.tfstate"
region       = "${REGION}"
encrypt      = true
use_lockfile = true
EOF
echo "Wrote terraform/envs/lab/backend.hcl"
echo "Next: cd terraform/envs/lab && terraform init -backend-config=backend.hcl"
