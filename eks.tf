##############################################################################
# eks.tf
# Author : Ram
# Purpose: Core EKS Cluster — encryption, logging, OIDC, access entries,
#          managed node groups, Fargate profiles, launch templates
##############################################################################

# ── KMS Key for Secrets Encryption ────────────────────────────────────────
resource "aws_kms_key" "eks" {
  count               = var.enable_cluster_encryption ? 1 : 0
  description         = "CMK for EKS cluster ${var.cluster_name} secrets encryption"
  enable_key_rotation = true
  deletion_window_in_days = 30

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-eks-kms" })
}

resource "aws_kms_alias" "eks" {
  count         = var.enable_cluster_encryption ? 1 : 0
  name          = "alias/${local.name_prefix}-eks"
  target_key_id = aws_kms_key.eks[0].key_id
}

# ── KMS Key for CloudWatch Logs ────────────────────────────────────────────
resource "aws_kms_key" "cloudwatch" {
  description             = "CMK for EKS CloudWatch logs"
  enable_key_rotation     = true
  deletion_window_in_days = 30

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Enable IAM User Permissions"
        Effect = "Allow"
        Principal = { AWS = "arn:${local.partition}:iam::${local.account_id}:root" }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "Allow CloudWatch Logs"
        Effect = "Allow"
        Principal = { Service = "logs.${var.aws_region}.amazonaws.com" }
        Action = [
          "kms:Encrypt*",
          "kms:Decrypt*",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:Describe*"
        ]
        Resource = "*"
      }
    ]
  })

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-cloudwatch-kms" })
}

# ── Main EKS Cluster ───────────────────────────────────────────────────────
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.11"

  cluster_name    = var.cluster_name
  cluster_version = var.cluster_version

  # ── Networking ──────────────────────────────────────────────────────────
  vpc_id                    = module.vpc.vpc_id
  subnet_ids                = module.vpc.private_subnets
  control_plane_subnet_ids  = module.vpc.intra_subnets

  # ── API Endpoint ────────────────────────────────────────────────────────
  cluster_endpoint_public_access       = var.cluster_endpoint_public_access
  cluster_endpoint_public_access_cidrs = var.cluster_endpoint_public_access_cidrs
  cluster_endpoint_private_access      = var.cluster_endpoint_private_access

  # ── Encryption ──────────────────────────────────────────────────────────
  cluster_encryption_config = var.enable_cluster_encryption ? {
    provider_key_arn = aws_kms_key.eks[0].arn
    resources        = ["secrets"]
  } : {}

  # ── Control-plane Logging ───────────────────────────────────────────────
  cluster_enabled_log_types              = var.cluster_log_types
  cloudwatch_log_group_retention_in_days = var.cluster_log_retention_days
  cloudwatch_log_group_kms_key_id        = aws_kms_key.cloudwatch.arn

  # ── EKS Access Management (new API — replaces aws-auth ConfigMap) ────────
  authentication_mode                      = "API_AND_CONFIG_MAP"
  enable_cluster_creator_admin_permissions = true

  access_entries = var.access_entries

  # ── EKS Managed Add-ons ──────────────────────────────────────────────────
  cluster_addons = {
    for name, config in var.cluster_addons : name => merge(config, {
      service_account_role_arn = try(
        module.irsa[name].iam_role_arn, null
      )
    })
  }

  # ── Managed Node Groups ──────────────────────────────────────────────────
  eks_managed_node_groups = {
    for ng_name, ng_config in var.node_groups : ng_name => {
      name = "${var.cluster_name}-${ng_name}"

      instance_types = ng_config.instance_types
      capacity_type  = ng_config.capacity_type
      ami_type       = ng_config.ami_type

      min_size     = ng_config.min_size
      max_size     = ng_config.max_size
      desired_size = ng_config.desired_size

      # ── Custom Launch Template ─────────────────────────────────────────
      use_custom_launch_template = true
      disk_size                  = null # Managed via lt block_device_mappings

      block_device_mappings = {
        xvda = {
          device_name = "/dev/xvda"
          ebs = {
            volume_size           = ng_config.disk_size
            volume_type           = "gp3"
            iops                  = 3000
            throughput            = 125
            encrypted             = true
            kms_key_id            = var.enable_cluster_encryption ? aws_kms_key.eks[0].arn : null
            delete_on_termination = true
          }
        }
      }

      # ── Metadata options — IMDSv2 required ───────────────────────────
      metadata_options = {
        http_endpoint               = "enabled"
        http_tokens                 = "required"
        http_put_response_hop_limit = 2
        instance_metadata_tags      = "disabled"
      }

      # ── Node Labels & Taints ─────────────────────────────────────────
      labels = ng_config.labels
      taints = ng_config.taints

      # ── Node Group Tags ──────────────────────────────────────────────
      tags = merge(local.common_tags, {
        "k8s.io/cluster-autoscaler/enabled"            = "true"
        "k8s.io/cluster-autoscaler/${var.cluster_name}" = "owned"
        "karpenter.sh/discovery"                       = var.cluster_name
      })

      # ── IAM ──────────────────────────────────────────────────────────
      iam_role_attach_cni_policy = true
      iam_role_additional_policies = {
        AmazonSSMManagedInstanceCore  = "arn:${local.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
        CloudWatchAgentServerPolicy   = "arn:${local.partition}:iam::aws:policy/CloudWatchAgentServerPolicy"
        AmazonEBSCSIDriverPolicy      = "arn:${local.partition}:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
      }

      update_config = {
        max_unavailable_percentage = 33
      }
    }
  }

  # ── Fargate Profiles ─────────────────────────────────────────────────────
  fargate_profiles = {
    for fp_name, fp_config in var.fargate_profiles : fp_name => {
      name      = "${var.cluster_name}-${fp_name}"
      selectors = fp_config.selectors

      subnet_ids = module.vpc.private_subnets

      tags = local.common_tags
    }
  }

  # ── Node Security Group Rules ────────────────────────────────────────────
  node_security_group_additional_rules = {
    ingress_self_all = {
      description = "Node to node all ports"
      protocol    = "-1"
      from_port   = 0
      to_port     = 0
      type        = "ingress"
      self        = true
    }
    egress_all = {
      description      = "All egress"
      protocol         = "-1"
      from_port        = 0
      to_port          = 0
      type             = "egress"
      cidr_blocks      = ["0.0.0.0/0"]
      ipv6_cidr_blocks = ["::/0"]
    }
    ingress_cluster_to_node_all = {
      description                   = "Cluster control plane to node groups"
      protocol                      = "tcp"
      from_port                     = 1025
      to_port                       = 65535
      type                          = "ingress"
      source_cluster_security_group = true
    }
  }

  # ── Cluster Security Group Rules ──────────────────────────────────────────
  cluster_security_group_additional_rules = {
    ingress_nodes_443 = {
      description                = "Nodes to cluster API"
      protocol                   = "tcp"
      from_port                  = 443
      to_port                    = 443
      type                       = "ingress"
      source_node_security_group = true
    }
  }

  tags = merge(local.common_tags, {
    "karpenter.sh/discovery" = var.cluster_name
  })
}

# ── GuardDuty EKS Protection ──────────────────────────────────────────────
resource "aws_guardduty_detector" "eks" {
  count  = var.enable_guardduty ? 1 : 0
  enable = true

  datasources {
    kubernetes {
      audit_logs { enable = true }
    }
    malware_protection {
      scan_ec2_instance_with_findings {
        ebs_volumes { enable = true }
      }
    }
  }

  tags = local.common_tags
}

# ── Security Hub ──────────────────────────────────────────────────────────
resource "aws_securityhub_account" "this" {
  count = var.enable_security_hub ? 1 : 0

  enable_default_standards = true
  auto_enable_controls     = true
}

resource "aws_securityhub_standards_subscription" "cis" {
  count         = var.enable_security_hub ? 1 : 0
  standards_arn = "arn:${local.partition}:securityhub:${var.aws_region}::standards/cis-aws-foundations-benchmark/v/1.4.0"
  depends_on    = [aws_securityhub_account.this]
}

resource "aws_securityhub_standards_subscription" "aws_foundational" {
  count         = var.enable_security_hub ? 1 : 0
  standards_arn = "arn:${local.partition}:securityhub:${var.aws_region}::standards/aws-foundational-security-best-practices/v/1.0.0"
  depends_on    = [aws_securityhub_account.this]
}

# ── Inspector V2 ──────────────────────────────────────────────────────────
resource "aws_inspector2_enabler" "eks" {
  count          = var.enable_inspector ? 1 : 0
  account_ids    = [local.account_id]
  resource_types = ["ECR", "EC2", "LAMBDA"]
}

# ── EFS for Shared Persistent Storage ─────────────────────────────────────
resource "aws_efs_file_system" "eks" {
  count          = var.enable_efs ? 1 : 0
  creation_token = "${local.name_prefix}-efs"
  encrypted      = true
  kms_key_id     = var.enable_cluster_encryption ? aws_kms_key.eks[0].arn : null

  performance_mode = "generalPurpose"
  throughput_mode  = "bursting"

  lifecycle_policy {
    transition_to_ia = "AFTER_30_DAYS"
  }

  lifecycle_policy {
    transition_to_primary_storage_class = "AFTER_1_ACCESS"
  }

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-efs" })
}

resource "aws_efs_mount_target" "eks" {
  count           = var.enable_efs ? length(module.vpc.private_subnets) : 0
  file_system_id  = aws_efs_file_system.eks[0].id
  subnet_id       = module.vpc.private_subnets[count.index]
  security_groups = [aws_security_group.efs[0].id]
}

resource "aws_security_group" "efs" {
  count       = var.enable_efs ? 1 : 0
  name        = "${local.name_prefix}-efs-sg"
  description = "EFS Security Group — NFS from nodes only"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "NFS from EKS nodes"
    from_port       = 2049
    to_port         = 2049
    protocol        = "tcp"
    security_groups = [module.eks.node_security_group_id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-efs-sg" })
}

# ── Storage Classes ────────────────────────────────────────────────────────
resource "kubernetes_storage_class" "gp3" {
  metadata {
    name = "gp3"
    annotations = {
      "storageclass.kubernetes.io/is-default-class" = "true"
    }
  }
  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy         = "Delete"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true

  parameters = {
    type       = "gp3"
    encrypted  = "true"
    iops       = "3000"
    throughput = "125"
  }

  depends_on = [module.eks]
}

resource "kubernetes_storage_class" "gp3_retain" {
  metadata {
    name = "gp3-retain"
  }
  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy         = "Retain"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true

  parameters = {
    type      = "gp3"
    encrypted = "true"
  }

  depends_on = [module.eks]
}

resource "kubernetes_storage_class" "efs" {
  count = var.enable_efs ? 1 : 0

  metadata {
    name = "efs-sc"
  }
  storage_provisioner    = "efs.csi.aws.com"
  reclaim_policy         = "Retain"
  volume_binding_mode    = "Immediate"
  allow_volume_expansion = true

  parameters = {
    provisioningMode = "efs-ap"
    fileSystemId     = aws_efs_file_system.eks[0].id
    directoryPerms   = "700"
    gidRangeStart    = "1000"
    gidRangeEnd      = "2000"
    basePath         = "/dynamic_provisioning"
  }

  depends_on = [module.eks]
}

# ── Patch gp2 StorageClass to remove default annotation ───────────────────
resource "null_resource" "remove_gp2_default" {
  provisioner "local-exec" {
    command = <<-EOT
      aws eks update-kubeconfig --name ${var.cluster_name} --region ${var.aws_region}
      kubectl patch storageclass gp2 -p '{"metadata": {"annotations":{"storageclass.kubernetes.io/is-default-class":"false"}}}' || true
    EOT
  }
  depends_on = [kubernetes_storage_class.gp3]
}
