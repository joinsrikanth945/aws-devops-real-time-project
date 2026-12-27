variable "name" {
  description = "Name prefix for the server and its role and security group."
  type        = string
}

variable "role" {
  description = "Role tag: Ansible's inventory puts the server into the group of this name."
  type        = string
  default     = "tools"
}

variable "ports" {
  description = "TCP ports the clients may reach, with a description each."
  type        = map(string)
  default = {
    "8082" = "Artifactory (router, UI, Docker registry) from the runner"
    "8200" = "Vault API from the runner"
  }
}

variable "sg_description" {
  description = "Security group description (changing it replaces the group, so each server keeps its own)."
  type        = string
  default     = "Tools server: Artifactory 8082 and Vault 8200, from the runner only."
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
  description = "m7i-flex.large (2 vCPU, 8 GiB) for Artifactory + PostgreSQL + Vault; c7i-flex.large (4 GiB) is enough for SonarQube."
  type        = string
  default     = "m7i-flex.large"
}

variable "disk_gb" {
  description = "Root disk: Docker images and the tools' data."
  type        = number
  default     = 40
}

variable "client_security_group_ids" {
  description = "Security groups that may reach the ports above: the runner."
  type        = list(string)
  default     = []
}
