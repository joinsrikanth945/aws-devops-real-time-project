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

# ---------------------------------------------------------------- GitLab server (chapter 5)
# Off by default: it costs money every hour. Turn on with enable_gitlab = true (needs enable_nat = true too:
# the private server downloads GitLab and reaches SSM through the NAT gateway).
data "aws_cloudformation_export" "artifacts_bucket" {
  name = "${var.project}-artifacts-bucket"
}

module "gitlab_server" {
  source = "../../modules/gitlab-server"
  count  = var.enable_gitlab ? 1 : 0

  name          = "${var.project}-gitlab"
  vpc_id        = module.network.vpc_id
  subnet_id     = module.network.private_subnet_ids[0]
  instance_type = var.gitlab_instance_type

  # chapter 6 (all off by default)
  data_disk_gb               = var.gitlab_data_disk_gb
  backup_bucket_arn          = var.enable_backups ? data.aws_cloudformation_export.backup_bucket_arn[0].value : null
  # Who may reach GitLab on 8929: the runner (jobs), and from chapter 8 the tools server (Vault reads GitLab's signing keys).
  allowed_security_group_ids = concat(
    var.enable_runner ? [module.gitlab_runner[0].security_group_id] : [],
    var.enable_tools ? [module.tools_server[0].security_group_id] : [],
    # Chapter 12: Flux, inside the cluster, reads the Git repository.
    var.enable_eks ? [module.eks[0].cluster_security_group_id] : [],
  )

  # The NAT gateway and its route must exist before the server boots, or the SSM agent can't register.
  depends_on = [module.network]
}

# ---------------------------------------------------------------- chapter 6: backups and the central runner
# The backup bucket lives in the bootstrap stack (CloudFormation), so backups survive "terraform destroy".
data "aws_cloudformation_export" "backup_bucket_arn" {
  count = var.enable_backups ? 1 : 0
  name  = "${var.project}-gitlab-backup-bucket-arn"
}

data "aws_cloudformation_export" "backup_bucket" {
  count = var.enable_backups ? 1 : 0
  name  = "${var.project}-gitlab-backup-bucket"
}

module "gitlab_runner" {
  source = "../../modules/gitlab-runner"
  count  = var.enable_runner ? 1 : 0

  name          = "${var.project}-runner"
  vpc_id        = module.network.vpc_id
  subnet_id     = module.network.private_subnet_ids[1] # the other availability zone
  instance_type = var.runner_instance_type

  depends_on = [module.network]
}

# ---------------------------------------------------------------- chapter 8: Artifactory + Vault
module "tools_server" {
  source = "../../modules/tools-server"
  count  = var.enable_tools ? 1 : 0

  name          = "${var.project}-tools"
  vpc_id        = module.network.vpc_id
  subnet_id     = module.network.private_subnet_ids[0]
  private_ip    = cidrhost(module.network.private_subnet_cidrs[0], 50) # always 10.20.128.50 with the default VPC range
  instance_type = var.tools_instance_type

  # Chapter 11: the EKS nodes pull TaskFlow's image from Artifactory, so the cluster's security group is a client too.
  client_security_group_ids = concat(
    [module.gitlab_runner[0].security_group_id],
    var.enable_eks ? [module.eks[0].cluster_security_group_id] : []
  )

  depends_on = [module.network]
}

# ---------------------------------------------------------------- chapter 9: SonarQube
# The same module as the tools server, with its own role tag, port and address.
module "quality_server" {
  source = "../../modules/tools-server"
  count  = var.enable_quality ? 1 : 0

  name           = "${var.project}-quality"
  role           = "quality"
  ports          = { "9000" = "SonarQube (UI and API) from the runner" }
  sg_description = "Quality server: SonarQube 9000, from the runner only."
  vpc_id         = module.network.vpc_id
  subnet_id      = module.network.private_subnet_ids[0]
  private_ip     = cidrhost(module.network.private_subnet_cidrs[0], 51) # always 10.20.128.51 with the default VPC range
  instance_type  = var.quality_instance_type
  disk_gb        = 30

  client_security_group_ids = [module.gitlab_runner[0].security_group_id]

  depends_on = [module.network]
}

# ---------------------------------------------------------------- chapter 10: the database
module "database" {
  source = "../../modules/database"
  count  = var.enable_database ? 1 : 0

  name       = var.project
  vpc_id     = module.network.vpc_id
  subnet_ids = module.network.private_subnet_ids # both private subnets: RDS needs two availability zones

  # The runner (migrations, tunnel), and from chapter 12 the EKS nodes: TaskFlow's pods keep their data here.
  client_security_group_ids = concat(
    [module.gitlab_runner[0].security_group_id],
    var.enable_eks ? [module.eks[0].cluster_security_group_id] : []
  )

  depends_on = [module.network]
}

# ---------------------------------------------------------------- chapter 11: Kubernetes (EKS)
module "eks" {
  source = "../../modules/eks"
  count  = var.enable_eks ? 1 : 0

  name        = "${var.project}-eks"
  subnet_ids  = module.network.private_subnet_ids
  admin_cidrs = [var.eks_admin_cidr]
  registry    = "${cidrhost(module.network.private_subnet_cidrs[0], 50)}:8082" # Artifactory on the tools server

  depends_on = [module.network]
}
