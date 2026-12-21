variable "name" {
  description = "Name prefix for the tools server and its role and security group."
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "subnet_id" {
  description = "Private subnet (no public IP; managed through AWS Systems Manager only)."
  type        = string
}

variable "private_ip" {
  description = "Fixed private address, so pipelines always find Artifactory and Vault at the same place after every rebuild."
  type        = string
}

variable "instance_type" {
  description = "m7i-flex.large (2 vCPU, 8 GiB): Artifactory (Java) + PostgreSQL + Vault. Free-plan eligible."
  type        = string
  default     = "m7i-flex.large"
}

variable "disk_gb" {
  description = "Root disk: Docker images and the artifacts stored in Artifactory."
  type        = number
  default     = 40
}

variable "client_security_group_ids" {
  description = "Security groups that may reach Artifactory (8082) and Vault (8200): the runner."
  type        = list(string)
  default     = []
}
