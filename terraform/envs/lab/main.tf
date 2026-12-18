terraform {
  required_version = ">= 1.10" # 1.10+ for S3-native state locking (use_lockfile), no DynamoDB table needed

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Values come from backend.hcl, written by scripts/ch03-bootstrap.sh from the CloudFormation outputs:
  #   terraform init -backend-config=backend.hcl
  backend "s3" {}
}

provider "aws" {
  region = var.region

  # Every resource Terraform creates gets these tags (the Config "required-tags" rule from chapter 2 checks Project).
  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
      Env       = "lab"
    }
  }
}

# ---------------------------------------------------------------- read what CloudFormation built (chapter 3)
# CloudFormation and Terraform working together: the bootstrap stack exports the artifacts bucket,
# and Terraform reads the export instead of hard-coding a name.
data "aws_cloudformation_export" "artifacts_bucket_arn" {
  name = "${var.project}-artifacts-bucket-arn"
}

# ---------------------------------------------------------------- network (chapter 3)
module "network" {
  source = "../../modules/network"

  name                 = "${var.project}-lab"
  cidr                 = var.vpc_cidr
  az_count             = 2
  enable_nat           = var.enable_nat
  flow_logs_bucket_arn = data.aws_cloudformation_export.artifacts_bucket_arn.value
}
