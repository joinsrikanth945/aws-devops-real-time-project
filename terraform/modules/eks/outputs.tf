output "cluster_name" {
  value = aws_eks_cluster.this.name
}

output "cluster_security_group_id" {
  description = "Created by EKS; the managed nodes use it. Tools servers let it in, so the nodes can pull from Artifactory."
  value       = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
}

output "kubernetes_version" {
  value = aws_eks_cluster.this.version
}
