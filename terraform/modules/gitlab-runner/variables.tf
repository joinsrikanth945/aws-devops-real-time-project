variable "name" {
  description = "Name prefix for the runner server and its role and security group."
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "subnet_id" {
  description = "Private subnet (no public IP; managed through AWS Systems Manager only)."
  type        = string
}

variable "instance_type" {
  description = "t3.small (2 vCPU, 2 GiB) is Free-plan eligible and enough for small Docker jobs."
  type        = string
  default     = "t3.small"
}

variable "disk_gb" {
  description = "Root disk: Docker images and job workspaces live here."
  type        = number
  default     = 30
}
