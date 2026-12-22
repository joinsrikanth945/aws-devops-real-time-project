variable "project" {
  description = "Project name; must match the CloudFormation stacks' Project parameter."
  type        = string
  default     = "awsdp"
}

variable "region" {
  type    = string
  default = "eu-north-1"
}

variable "vpc_cidr" {
  type    = string
  default = "10.20.0.0/16"
}

variable "enable_nat" {
  description = "Turn on only for the chapters that need private subnets to reach the internet (EKS, runners)."
  type        = bool
  default     = false
}

variable "enable_gitlab" {
  description = "Chapter 5: create the GitLab server. Costs money every hour; needs enable_nat = true."
  type        = bool
  default     = false

  validation {
    condition     = !var.enable_gitlab || var.enable_nat
    error_message = "enable_gitlab = true needs enable_nat = true: the private server downloads GitLab and reaches SSM through the NAT gateway."
  }
}

variable "gitlab_instance_type" {
  description = "m7i-flex.large: 2 vCPU, 8 GiB, Free-plan eligible. GitLab needs about 8 GB of memory."
  type        = string
  default     = "m7i-flex.large"
}

# ---------------------------------------------------------------- chapter 6
variable "gitlab_data_disk_gb" {
  description = "Chapter 6: separate encrypted disk for Gitaly (repositories). 0 = none."
  type        = number
  default     = 0
}

variable "enable_backups" {
  description = "Chapter 6: let the GitLab server write backups to the bootstrap stack's backup bucket."
  type        = bool
  default     = false

  validation {
    condition     = !var.enable_backups || var.enable_gitlab
    error_message = "enable_backups = true needs enable_gitlab = true."
  }
}

variable "enable_runner" {
  description = "Chapter 6: create the central GitLab Runner server (t3.small, ~$0.02/hour)."
  type        = bool
  default     = false

  validation {
    condition     = !var.enable_runner || var.enable_gitlab
    error_message = "enable_runner = true needs enable_gitlab = true (the runner registers with GitLab)."
  }
}

variable "runner_instance_type" {
  description = "t3.small: Free-plan eligible, enough for small Docker jobs."
  type        = string
  default     = "t3.small"
}

# ---------------------------------------------------------------- chapter 8
variable "enable_tools" {
  description = "Chapter 8: the tools server with Artifactory and Vault (m7i-flex.large, ~$0.10/hour)."
  type        = bool
  default     = false

  validation {
    condition     = !var.enable_tools || var.enable_runner
    error_message = "enable_tools = true needs enable_runner = true (only the runner may reach the tools server)."
  }
}

variable "tools_instance_type" {
  description = "m7i-flex.large: 8 GiB for Artifactory (Java), PostgreSQL and Vault."
  type        = string
  default     = "m7i-flex.large"
}

variable "enable_quality" {
  description = "Chapter 9: the quality server with SonarQube (c7i-flex.large, ~$0.09/hour)."
  type        = bool
  default     = false

  validation {
    condition     = !var.enable_quality || var.enable_runner
    error_message = "enable_quality = true needs enable_runner = true (only the runner may reach SonarQube)."
  }
}

variable "quality_instance_type" {
  description = "c7i-flex.large: 4 GiB for SonarQube (Java + its search engine) and its PostgreSQL."
  type        = string
  default     = "c7i-flex.large"
}

variable "enable_database" {
  description = "Chapter 10: PostgreSQL on RDS (db.t4g.micro, ~$0.02/hour). Takes about 10 minutes to create."
  type        = bool
  default     = false

  validation {
    condition     = !var.enable_database || var.enable_runner
    error_message = "enable_database = true needs enable_runner = true (the runner runs the migrations)."
  }
}

variable "enable_eks" {
  description = "Chapter 11: EKS cluster + 2 nodes (~$0.30/hour: control plane $0.10 + nodes). ~15-20 minutes to create."
  type        = bool
  default     = false

  validation {
    condition     = !var.enable_eks || var.enable_tools
    error_message = "enable_eks = true needs enable_tools = true (the nodes pull TaskFlow's image from Artifactory)."
  }
}

variable "eks_admin_cidr" {
  description = "Your public IP as x.x.x.x/32: the only address that may reach the Kubernetes API (kubectl)."
  type        = string
  default     = ""

  validation {
    condition     = var.eks_admin_cidr == "" || can(cidrhost(var.eks_admin_cidr, 0))
    error_message = "eks_admin_cidr must look like 203.0.113.7/32."
  }

  validation {
    condition     = !var.enable_eks || var.eks_admin_cidr != ""
    error_message = "enable_eks = true needs eks_admin_cidr (your public IP as x.x.x.x/32)."
  }
}
