# A tools server: one private EC2 instance that runs tools in Docker (chapter 8: Artifactory + Vault,
# chapter 9: SonarQube). Private subnet, fixed private IP, no SSH. Only the client security groups (the runner)
# may reach it, and only on the ports given in var.ports.

data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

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

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "this" {
  name = "${var.name}-profile"
  role = aws_iam_role.this.name
}

resource "aws_security_group" "this" {
  name        = "${var.name}-sg"
  description = var.sg_description
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name}-sg" }
}

resource "aws_vpc_security_group_egress_rule" "all_out" {
  security_group_id = aws_security_group.this.id
  description       = "Outbound: GitLab (Vault checks job tokens), images and packages (via NAT), SSM"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

# One rule per port and client. The keys ("8082-0") are known at plan time; the runner's security group ID
# inside the value is only known after it's created in the same apply, which is fine for for_each values.
locals {
  ingress = {
    for pair in setproduct(keys(var.ports), range(length(var.client_security_group_ids))) :
    "${pair[0]}-${pair[1]}" => {
      port        = tonumber(pair[0])
      description = var.ports[pair[0]]
      client      = var.client_security_group_ids[pair[1]]
    }
  }
}

resource "aws_vpc_security_group_ingress_rule" "this" {
  for_each                     = local.ingress
  security_group_id            = aws_security_group.this.id
  description                  = each.value.description
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
  referenced_security_group_id = each.value.client
}

# Chapter 8 had one named rule per port; tell Terraform they moved, so it doesn't delete and recreate them.
moved {
  from = aws_vpc_security_group_ingress_rule.artifactory[0]
  to   = aws_vpc_security_group_ingress_rule.this["8082-0"]
}

moved {
  from = aws_vpc_security_group_ingress_rule.vault[0]
  to   = aws_vpc_security_group_ingress_rule.this["8200-0"]
}

resource "aws_instance" "this" {
  ami                         = data.aws_ssm_parameter.ubuntu.value
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  private_ip                  = var.private_ip
  vpc_security_group_ids      = [aws_security_group.this.id]
  iam_instance_profile        = aws_iam_instance_profile.this.name
  associate_public_ip_address = false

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
    Role = var.role # Ansible finds the server by this tag (group "tools", "quality", ...)
  }

  lifecycle {
    ignore_changes = [ami]
  }
}
