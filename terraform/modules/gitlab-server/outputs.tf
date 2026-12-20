output "instance_id" {
  description = "Use it with SSM: aws ssm start-session --target <instance_id>"
  value       = aws_instance.this.id
}

output "private_ip" {
  value = aws_instance.this.private_ip
}

output "security_group_id" {
  value = aws_security_group.this.id
}

output "role_name" {
  value = aws_iam_role.this.name
}

output "data_volume_id" {
  description = "Chapter 6: the Gitaly data disk (null if none)."
  value       = var.data_disk_gb > 0 ? aws_ebs_volume.data[0].id : null
}
