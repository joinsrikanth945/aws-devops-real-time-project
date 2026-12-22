variable "name" {
  description = "Cluster name (also the prefix of its roles and log group)."
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes minor version. 1.35 now, so chapter 11b can show an upgrade to 1.36."
  type        = string
  default     = "1.35"
}

variable "subnet_ids" {
  description = "Private subnets in two availability zones: the nodes live here, and the control plane's network interfaces."
  type        = list(string)
}

variable "admin_cidrs" {
  description = "Who may reach the Kubernetes API from the internet: your own public IP as x.x.x.x/32. Everyone else is refused."
  type        = list(string)
}

variable "node_instance_type" {
  description = "c7i-flex.large (2 vCPU, 4 GiB): Free-plan eligible, enough for TaskFlow and the system pods."
  type        = string
  default     = "c7i-flex.large"
}

variable "node_count" {
  description = "Nodes to run. Scale to 0 overnight (the control plane keeps running and keeps costing $0.10/hour)."
  type        = number
  default     = 2
}

variable "registry" {
  description = "Artifactory's Docker registry inside the VPC (host:port). The nodes may pull from it over plain HTTP."
  type        = string
}
