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
