# Chapter 5: one EC2 server for GitLab, in a private subnet, with no SSH and no open ports.
# Access (shell and the web page) goes through AWS Systems Manager (SSM) Session Manager only.

# Latest Ubuntu 24.04 LTS image, looked up from Canonical's public SSM parameter (no hard-coded AMI ID).
data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

# ---------------------------------------------------------------- IAM: let SSM manage the server
data "aws_iam_policy_document" "assume_ec2" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = "${var.name}-role"
  assume_role_policy = data.aws_iam_policy_document.assume_ec2.json
}

# AWS-managed policy: exactly what the SSM agent needs (Session Manager, Run Command). Nothing else.
resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "this" {
  name = "${var.name}-profile"
  role = aws_iam_role.this.name
}

# ---------------------------------------------------------------- security group: nothing comes in
resource "aws_security_group" "this" {
  name        = "${var.name}-sg"
  description = "GitLab server: no inbound rules at all (access via SSM). Outbound for packages and SSM."
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name}-sg" }
}

resource "aws_vpc_security_group_egress_rule" "all_out" {
  security_group_id = aws_security_group.this.id
  description       = "Outbound: package downloads (via NAT), SSM endpoints, S3 (gateway endpoint)"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

# ---------------------------------------------------------------- the server
resource "aws_instance" "this" {
  ami                         = data.aws_ssm_parameter.ubuntu.value
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = [aws_security_group.this.id]
  iam_instance_profile        = aws_iam_instance_profile.this.name
  associate_public_ip_address = false # private subnet: not reachable from the internet

  # IMDSv2 only: protects the server's temporary credentials from SSRF-style attacks.
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.disk_gb
    encrypted             = true
    delete_on_termination = true
    tags                  = { Name = "${var.name}-root" }
  }

  tags = {
    Name = var.name
    Role = "gitlab" # Ansible finds the server by this tag
  }

  lifecycle {
    # A newer Ubuntu image appears every few weeks; don't replace a running GitLab because of it.
    ignore_changes = [ami]
  }
}

# ================================================================ chapter 6
# ---------------------------------------------------------------- a separate disk for Gitaly (repositories)
# Data on its own volume: it can be resized, snapshotted and backed up independently of the system disk.
resource "aws_ebs_volume" "data" {
  count             = var.data_disk_gb > 0 ? 1 : 0
  availability_zone = aws_instance.this.availability_zone
  size              = var.data_disk_gb
  type              = "gp3"
  encrypted         = true
  tags              = { Name = "${var.name}-gitaly-data" }
}

resource "aws_volume_attachment" "data" {
  count       = var.data_disk_gb > 0 ? 1 : 0
  device_name = "/dev/sdf" # Ansible finds the disk by its volume ID (on Nitro servers it shows up as an NVMe device)
  volume_id   = aws_ebs_volume.data[0].id
  instance_id = aws_instance.this.id
  # The disk is mounted and in use: detaching it from a running server can leave it stuck "busy".
  # Stop the server first (only matters on replace/destroy).
  stop_instance_before_detaching = true
}

# ---------------------------------------------------------------- backups: write and read only the backup bucket
data "aws_iam_policy_document" "backups" {
  count = var.backup_bucket_arn == null ? 0 : 1

  statement {
    sid       = "ListBackupBucket"
    actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
    resources = [var.backup_bucket_arn]
  }

  statement {
    sid = "ReadWriteBackups"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
      "s3:AbortMultipartUpload",
      "s3:ListMultipartUploadParts",
    ]
    resources = ["${var.backup_bucket_arn}/*"]
  }
}

resource "aws_iam_role_policy" "backups" {
  count  = var.backup_bucket_arn == null ? 0 : 1
  name   = "gitlab-backups"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.backups[0].json
}

# ---------------------------------------------------------------- the runner may reach GitLab, nothing else may
resource "aws_vpc_security_group_ingress_rule" "from_allowed" {
  # count, not for_each: the runner's security group ID is only known after it's created in the same apply.
  count = length(var.allowed_security_group_ids)

  security_group_id            = aws_security_group.this.id
  description                  = "GitLab web/API (port 8929) from the runner, inside the VPC only"
  ip_protocol                  = "tcp"
  from_port                    = 8929
  to_port                      = 8929
  referenced_security_group_id = var.allowed_security_group_ids[count.index]
}
