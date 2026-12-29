output "vpc_id" {
  value = module.network.vpc_id
}

output "public_subnet_ids" {
  value = module.network.public_subnet_ids
}

output "private_subnet_ids" {
  value = module.network.private_subnet_ids
}

output "nat_enabled" {
  value = module.network.nat_enabled
}

output "artifacts_bucket" {
  description = "Ansible's SSM connection uses this bucket to move files to the server."
  value       = data.aws_cloudformation_export.artifacts_bucket.value
}

output "gitlab_instance_id" {
  value = var.enable_gitlab ? module.gitlab_server[0].instance_id : null
}

output "gitlab_git_url" {
  description = "Chapter 12: where Flux, inside the VPC, clones TaskFlow's repository."
  value       = var.enable_gitlab ? "http://${module.gitlab_server[0].private_ip}:8929/root/taskflow.git" : null
}

output "gitlab_tunnel_command" {
  description = "Opens the GitLab web page on http://localhost:8929 through SSM (no open ports)."
  value       = var.enable_gitlab ? "aws ssm start-session --target ${module.gitlab_server[0].instance_id} --document-name AWS-StartPortForwardingSession --parameters \"portNumber=8929,localPortNumber=8929\"" : null
}

# ---------------------------------------------------------------- chapter 6
output "backup_bucket" {
  value = var.enable_backups ? data.aws_cloudformation_export.backup_bucket[0].value : null
}

output "gitlab_data_volume_id" {
  value = var.enable_gitlab ? module.gitlab_server[0].data_volume_id : null
}

output "runner_instance_id" {
  value = var.enable_runner ? module.gitlab_runner[0].instance_id : null
}

# ---------------------------------------------------------------- chapter 8
output "tools_instance_id" {
  value = var.enable_tools ? module.tools_server[0].instance_id : null
}

output "tools_private_ip" {
  description = "Artifactory: http://<ip>:8082, Vault: http://<ip>:8200 (inside the VPC)."
  value       = var.enable_tools ? module.tools_server[0].private_ip : null
}

output "artifactory_tunnel_command" {
  description = "Opens Artifactory on http://localhost:8082 through SSM."
  value       = var.enable_tools ? "aws ssm start-session --target ${module.tools_server[0].instance_id} --document-name AWS-StartPortForwardingSession --parameters \"portNumber=8082,localPortNumber=8082\"" : null
}

output "vault_tunnel_command" {
  description = "Opens Vault on http://localhost:8200 through SSM."
  value       = var.enable_tools ? "aws ssm start-session --target ${module.tools_server[0].instance_id} --document-name AWS-StartPortForwardingSession --parameters \"portNumber=8200,localPortNumber=8200\"" : null
}

# ---------------------------------------------------------------- chapter 9
output "quality_instance_id" {
  value = var.enable_quality ? module.quality_server[0].instance_id : null
}

output "quality_private_ip" {
  description = "SonarQube: http://<ip>:9000 (inside the VPC)."
  value       = var.enable_quality ? module.quality_server[0].private_ip : null
}

output "sonarqube_tunnel_command" {
  description = "Opens SonarQube on http://localhost:9000 through SSM."
  value       = var.enable_quality ? "aws ssm start-session --target ${module.quality_server[0].instance_id} --document-name AWS-StartPortForwardingSession --parameters \"portNumber=9000,localPortNumber=9000\"" : null
}

# ---------------------------------------------------------------- chapter 10
output "db_address" {
  description = "Private DNS name of PostgreSQL (port 5432)."
  value       = var.enable_database ? module.database[0].address : null
}

output "db_tunnel_command" {
  description = "Opens PostgreSQL on localhost:5432 through SSM, via the runner (the only server the database lets in)."
  value       = var.enable_database ? "aws ssm start-session --target ${module.gitlab_runner[0].instance_id} --document-name AWS-StartPortForwardingSessionToRemoteHost --parameters \"host=${module.database[0].address},portNumber=5432,localPortNumber=5432\"" : null
}

# ---------------------------------------------------------------- chapter 11
output "eks_cluster_name" {
  value = var.enable_eks ? module.eks[0].cluster_name : null
}

output "eks_kubeconfig_command" {
  description = "Writes the cluster into ~/.kube/config, so kubectl can talk to it (login with your AWS identity)."
  value       = var.enable_eks ? "aws eks update-kubeconfig --name ${module.eks[0].cluster_name} --alias awsdp" : null
}
