variable "name" {
  description = "Name prefix: the database instance is called <name>-taskflow."
  type        = string
}

variable "vpc_id" {
  description = "VPC of the database."
  type        = string
}

variable "subnet_ids" {
  description = "Private subnets in at least two availability zones (RDS requires two for a subnet group)."
  type        = list(string)
}

variable "client_security_group_ids" {
  description = "Security groups that may reach PostgreSQL (5432): the runner (Flyway migrations, the tunnel)."
  type        = list(string)
}

variable "engine_version" {
  description = "PostgreSQL major version. RDS picks the newest minor version and upgrades minor versions by itself."
  type        = string
  default     = "17"
}

variable "instance_class" {
  description = "db.t4g.micro: 2 vCPU (burstable), 1 GiB. The smallest class; enough for TaskFlow."
  type        = string
  default     = "db.t4g.micro"
}

variable "storage_gb" {
  description = "Encrypted gp3 storage in GB (20 is the minimum for gp3)."
  type        = number
  default     = 20
}
