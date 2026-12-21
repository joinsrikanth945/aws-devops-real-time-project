output "instance_id" {
  value = aws_instance.this.id
}

output "private_ip" {
  value = aws_instance.this.private_ip
}

output "security_group_id" {
  description = "Given to the GitLab server module: Vault fetches GitLab's signing keys (JWKS) on 8929."
  value       = aws_security_group.this.id
}
