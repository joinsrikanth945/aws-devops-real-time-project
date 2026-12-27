# Chapter 10: TaskFlow's database. PostgreSQL on Amazon RDS: AWS installs, patches and backs it up.
# Private subnets only, encrypted, no public address. Only the client security groups (the runner) reach port 5432.
# The master password is created and kept by RDS in AWS Secrets Manager: it never appears in Terraform or its state.

resource "aws_db_subnet_group" "this" {
  name        = "${var.name}-db"
  description = "TaskFlow database: private subnets in two availability zones"
  subnet_ids  = var.subnet_ids

  tags = { Name = "${var.name}-db" }
}

resource "aws_security_group" "this" {
  name        = "${var.name}-db"
  description = "TaskFlow database: PostgreSQL 5432 from the runner only."
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-db" }
}

resource "aws_vpc_security_group_ingress_rule" "postgres" {
  count                        = length(var.client_security_group_ids)
  security_group_id            = aws_security_group.this.id
  description                  = "PostgreSQL from the runner (migrations, tunnel)"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = var.client_security_group_ids[count.index]
}

resource "aws_db_instance" "this" {
  identifier     = "${var.name}-taskflow"
  engine         = "postgres"
  engine_version = var.engine_version
  instance_class = var.instance_class

  db_name                     = "taskflow"
  username                    = "taskflow_admin"
  manage_master_user_password = true # RDS keeps the password in Secrets Manager (Ansible copies it into Vault)

  allocated_storage = var.storage_gb
  storage_type      = "gp3"
  storage_encrypted = true

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.this.id]
  publicly_accessible    = false
  multi_az               = false # one zone: fine for a lab, real production uses two

  backup_retention_period    = 1 # daily automatic backups, kept one day
  auto_minor_version_upgrade = true
  apply_immediately          = true

  # Lab: destroy must leave nothing behind. Real teams keep deletion_protection on and take a final snapshot.
  deletion_protection = false
  skip_final_snapshot = true

  tags = { Name = "${var.name}-taskflow" }
}
