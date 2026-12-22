# Chapter 11: TaskFlow's Kubernetes cluster on Amazon EKS.
# AWS runs the control plane (the "harbour master"); we run a managed node group (the "docks") in the private subnets.
# The API is reachable from the internet only from var.admin_cidrs, and only with an AWS identity that has an access entry.

data "aws_partition" "current" {}

locals {
  policy = "arn:${data.aws_partition.current.partition}:iam::aws:policy"
}

# ---------------------------------------------------------------- the control plane
resource "aws_iam_role" "cluster" {
  name = "${var.name}-cluster-role"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "eks.amazonaws.com" }, Action = ["sts:AssumeRole", "sts:TagSession"] }]
  })
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.cluster.name
  policy_arn = "${local.policy}/AmazonEKSClusterPolicy"
}

# Control plane logs (API calls and the audit trail), kept one day: enough to look, cheap to keep.
resource "aws_cloudwatch_log_group" "cluster" {
  name              = "/aws/eks/${var.name}/cluster"
  retention_in_days = 1
}

resource "aws_eks_cluster" "this" {
  name     = var.name
  version  = var.kubernetes_version
  role_arn = aws_iam_role.cluster.arn

  vpc_config {
    subnet_ids              = var.subnet_ids
    endpoint_private_access = true            # nodes talk to the API inside the VPC
    endpoint_public_access  = true            # kubectl from your PC ...
    public_access_cidrs     = var.admin_cidrs # ... but only from your IP
  }

  access_config {
    authentication_mode                         = "API" # who may use the cluster: EKS access entries (no aws-auth ConfigMap)
    bootstrap_cluster_creator_admin_permissions = true  # the identity that runs terraform apply (you) becomes cluster admin
  }

  enabled_cluster_log_types = ["api", "audit"]

  depends_on = [aws_iam_role_policy_attachment.cluster, aws_cloudwatch_log_group.cluster]
}

# ---------------------------------------------------------------- the nodes
resource "aws_iam_role" "node" {
  name = "${var.name}-node-role"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ec2.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy_attachment" "node" {
  for_each = toset([
    "AmazonEKSWorkerNodePolicy",          # join the cluster
    "AmazonEKS_CNI_Policy",               # give pods addresses from the VPC
    "AmazonEC2ContainerRegistryReadOnly", # pull the add-ons' images (from AWS's own registry)
    "AmazonSSMManagedInstanceCore",       # Session Manager into a node when debugging, no SSH
  ])
  role       = aws_iam_role.node.name
  policy_arn = "${local.policy}/${each.value}"
}

# Artifactory speaks plain HTTP inside the VPC (lab). containerd must be told it may pull from it.
# AL2023 nodes read /etc/containerd/certs.d/<registry>/hosts.toml for every pull.
resource "aws_launch_template" "node" {
  name_prefix = "${var.name}-node-"

  metadata_options {
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 2
  }

  user_data = base64encode(<<-EOT
    MIME-Version: 1.0
    Content-Type: multipart/mixed; boundary="//"

    --//
    Content-Type: text/x-shellscript; charset="us-ascii"

    #!/bin/bash
    mkdir -p "/etc/containerd/certs.d/${var.registry}"
    cat > "/etc/containerd/certs.d/${var.registry}/hosts.toml" <<'TOML'
    server = "http://${var.registry}"
    [host."http://${var.registry}"]
      capabilities = ["pull", "resolve"]
      skip_verify = true
    TOML
    --//--
    EOT
  )

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${var.name}-node" }
  }
}

resource "aws_eks_node_group" "this" {
  cluster_name    = aws_eks_cluster.this.name
  node_group_name = "${var.name}-nodes"
  node_role_arn   = aws_iam_role.node.arn
  subnet_ids      = var.subnet_ids
  ami_type        = "AL2023_x86_64_STANDARD"
  instance_types  = [var.node_instance_type]
  capacity_type   = "ON_DEMAND"

  scaling_config {
    desired_size = var.node_count
    min_size     = 0
    max_size     = 3
  }

  update_config {
    max_unavailable = 1
  }

  launch_template {
    id      = aws_launch_template.node.id
    version = aws_launch_template.node.latest_version
  }

  depends_on = [aws_iam_role_policy_attachment.node]
}

# ---------------------------------------------------------------- add-ons (AWS installs and updates them)
resource "aws_eks_addon" "this" {
  for_each = toset(["vpc-cni", "kube-proxy", "coredns"])

  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = each.value
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  depends_on = [aws_eks_node_group.this] # CoreDNS needs nodes to run on
}
