output "instance_id" {
  value = aws_instance.this.id
}

output "security_group_id" {
  description = "Given to the GitLab server module, so this runner (and only this runner) may reach GitLab on 8929."
  value       = aws_security_group.this.id
}
