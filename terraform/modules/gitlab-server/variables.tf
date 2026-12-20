variable "name" {
  description = "Name prefix for the server and its role and security group."
  type        = string
}

variable "vpc_id" {
  description = "VPC the server lives in."
  type        = string
}

variable "subnet_id" {
  description = "Private subnet for the server (no public IP; reached only through AWS Systems Manager)."
  type        = string
}

variable "instance_type" {
  description = "GitLab needs about 8 GB of memory. m7i-flex.large (2 vCPU, 8 GiB) is the largest Free-plan eligible type."
  type        = string
  default     = "m7i-flex.large"
}

variable "disk_gb" {
  description = "Root disk size in GB (encrypted gp3). GitLab itself needs about 10 GB; the rest is for repositories and backups."
  type        = number
  default     = 40

  validation {
    condition     = var.disk_gb >= 30 && var.disk_gb <= 200
    error_message = "disk_gb must be between 30 and 200."
  }
}

# ---------------------------------------------------------------- chapter 6
variable "data_disk_gb" {
  description = "Chapter 6: size of a separate encrypted disk for Gitaly (the Git repositories). 0 = no separate disk."
  type        = number
  default     = 0

  validation {
    condition     = var.data_disk_gb == 0 || (var.data_disk_gb >= 10 && var.data_disk_gb <= 500)
    error_message = "data_disk_gb must be 0 (no data disk) or between 10 and 500."
  }
}

variable "backup_bucket_arn" {
  description = "Chapter 6: S3 bucket for GitLab backups. The server may write and read only there. null = no backups."
  type        = string
  default     = null
}

variable "allowed_security_group_ids" {
  description = "Chapter 6: security groups (e.g. the runner) allowed to reach GitLab on port 8929 inside the VPC."
  type        = list(string)
  default     = []
}
