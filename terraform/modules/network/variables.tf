variable "name" {
  description = "Name prefix for every network resource."
  type        = string
}

variable "cidr" {
  description = "VPC address range."
  type        = string
  default     = "10.20.0.0/16"

  validation {
    condition     = can(cidrhost(var.cidr, 0))
    error_message = "cidr must be a valid IPv4 CIDR block, for example 10.20.0.0/16."
  }
}

variable "az_count" {
  description = "How many availability zones to use (EKS and RDS need at least 2)."
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3
    error_message = "az_count must be 2 or 3."
  }
}

variable "enable_nat" {
  description = "Create one NAT gateway so private subnets can reach the internet. Costs money every hour."
  type        = bool
  default     = false
}

variable "flow_logs_bucket_arn" {
  description = "S3 bucket ARN for VPC flow logs (rejected traffic). null = no flow logs."
  type        = string
  default     = null
}
