output "identifier" {
  description = "RDS instance name (Ansible finds the database and its secret by it)."
  value       = aws_db_instance.this.identifier
}

output "address" {
  description = "Private DNS name of the database."
  value       = aws_db_instance.this.address
}

output "port" {
  value = aws_db_instance.this.port
}

output "master_secret_arn" {
  description = "Secrets Manager secret with the master user name and password (created by RDS)."
  value       = aws_db_instance.this.master_user_secret[0].secret_arn
}

output "security_group_id" {
  value = aws_security_group.this.id
}
