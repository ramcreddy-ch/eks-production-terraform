##############################################################################
# irsa.tf
# Author : Ram
# Purpose: IRSA (IAM Roles for Service Accounts) for all core add-ons
##############################################################################

# ── AWS Load Balancer Controller ──────────────────────────────────────────
module "irsa_aws_load_balancer_controller" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.39"

  role_name = "${local.name_prefix}-aws-lbc"

  attach_load_balancer_controller_policy = true

  oidc_providers = {
    ex = {
      provider_arn               = local.oidc_provider_arn
      namespace_service_accounts = ["kube-system:aws-load-balancer-controller"]
    }
  }

  tags = local.common_tags
}

# ── External DNS ──────────────────────────────────────────────────────────
module "irsa_external_dns" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.39"

  role_name = "${local.name_prefix}-external-dns"

  attach_external_dns_policy    = true
  external_dns_hosted_zone_arns = var.route53_zone_id != "" ? [
    "arn:${local.partition}:route53:::hostedzone/${var.route53_zone_id}"
  ] : ["arn:${local.partition}:route53:::hostedzone/*"]

  oidc_providers = {
    ex = {
      provider_arn               = local.oidc_provider_arn
      namespace_service_accounts = ["kube-system:external-dns"]
    }
  }

  tags = local.common_tags
}

# ── Cert Manager ──────────────────────────────────────────────────────────
module "irsa_cert_manager" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.39"

  role_name = "${local.name_prefix}-cert-manager"

  attach_cert_manager_policy    = true
  cert_manager_hosted_zone_arns = var.route53_zone_id != "" ? [
    "arn:${local.partition}:route53:::hostedzone/${var.route53_zone_id}"
  ] : ["arn:${local.partition}:route53:::hostedzone/*"]

  oidc_providers = {
    ex = {
      provider_arn               = local.oidc_provider_arn
      namespace_service_accounts = ["cert-manager:cert-manager"]
    }
  }

  tags = local.common_tags
}

# ── Cluster Autoscaler ────────────────────────────────────────────────────
module "irsa_cluster_autoscaler" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.39"

  role_name = "${local.name_prefix}-cluster-autoscaler"

  attach_cluster_autoscaler_policy = true
  cluster_autoscaler_cluster_names = [var.cluster_name]

  oidc_providers = {
    ex = {
      provider_arn               = local.oidc_provider_arn
      namespace_service_accounts = ["kube-system:cluster-autoscaler"]
    }
  }

  tags = local.common_tags
}

# ── EBS CSI Driver ─────────────────────────────────────────────────────────
module "irsa_ebs_csi_driver" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.39"

  role_name = "${local.name_prefix}-ebs-csi-driver"

  attach_ebs_csi_policy = true

  oidc_providers = {
    ex = {
      provider_arn               = local.oidc_provider_arn
      namespace_service_accounts = ["kube-system:ebs-csi-controller-sa"]
    }
  }

  tags = local.common_tags
}

# ── EFS CSI Driver ─────────────────────────────────────────────────────────
module "irsa_efs_csi_driver" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.39"

  role_name = "${local.name_prefix}-efs-csi-driver"

  attach_efs_csi_policy = true

  oidc_providers = {
    ex = {
      provider_arn               = local.oidc_provider_arn
      namespace_service_accounts = ["kube-system:efs-csi-controller-sa"]
    }
  }

  tags = local.common_tags
}

# ── VPC CNI ───────────────────────────────────────────────────────────────
module "irsa_vpc_cni" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.39"

  role_name = "${local.name_prefix}-vpc-cni"

  attach_vpc_cni_policy = true
  vpc_cni_enable_ipv4   = true

  oidc_providers = {
    ex = {
      provider_arn               = local.oidc_provider_arn
      namespace_service_accounts = ["kube-system:aws-node"]
    }
  }

  tags = local.common_tags
}

# ── Karpenter ─────────────────────────────────────────────────────────────
module "irsa_karpenter" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.39"

  role_name = "${local.name_prefix}-karpenter-controller"

  attach_karpenter_controller_policy = true

  karpenter_controller_cluster_name       = var.cluster_name
  karpenter_controller_node_iam_role_arns = [local.node_iam_role_arn]

  attach_karpenter_controller_full_access_policy = false

  oidc_providers = {
    ex = {
      provider_arn               = local.oidc_provider_arn
      namespace_service_accounts = ["kube-system:karpenter"]
    }
  }

  tags = local.common_tags
}

# ── Velero ─────────────────────────────────────────────────────────────────
module "irsa_velero" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.39"

  count     = var.enable_velero ? 1 : 0
  role_name = "${local.name_prefix}-velero"

  attach_velero_policy  = true
  velero_s3_bucket_arns = ["arn:${local.partition}:s3:::${local.velero_bucket}"]

  oidc_providers = {
    ex = {
      provider_arn               = local.oidc_provider_arn
      namespace_service_accounts = ["velero:velero"]
    }
  }

  tags = local.common_tags
}

# ── External Secrets ──────────────────────────────────────────────────────
module "irsa_external_secrets" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.39"

  count     = var.enable_external_secrets ? 1 : 0
  role_name = "${local.name_prefix}-external-secrets"

  attach_external_secrets_policy                        = true
  external_secrets_secrets_manager_create_permission    = true
  external_secrets_ssm_parameter_store_create_permission = true

  oidc_providers = {
    ex = {
      provider_arn               = local.oidc_provider_arn
      namespace_service_accounts = ["external-secrets:external-secrets-sa"]
    }
  }

  tags = local.common_tags
}

# ── AWS Secrets Store CSI Driver ──────────────────────────────────────────
module "irsa_secrets_store_csi" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.39"

  count     = var.enable_secrets_store_csi ? 1 : 0
  role_name = "${local.name_prefix}-secrets-store-csi"

  # Custom policy for Secrets Manager + SSM access
  role_policy_arns = {
    secrets = aws_iam_policy.secrets_store_csi[0].arn
  }

  oidc_providers = {
    ex = {
      provider_arn               = local.oidc_provider_arn
      namespace_service_accounts = ["kube-system:secrets-store-csi-driver"]
    }
  }

  tags = local.common_tags
}

resource "aws_iam_policy" "secrets_store_csi" {
  count       = var.enable_secrets_store_csi ? 1 : 0
  name        = "${local.name_prefix}-secrets-store-csi"
  description = "Allow Secrets Store CSI driver to read Secrets Manager and SSM"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "secretsmanager:DescribeSecret"
        ]
        Resource = "arn:${local.partition}:secretsmanager:${var.aws_region}:${local.account_id}:secret:*"
      },
      {
        Effect = "Allow"
        Action = [
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath"
        ]
        Resource = "arn:${local.partition}:ssm:${var.aws_region}:${local.account_id}:parameter/*"
      },
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt"
        ]
        Resource = "*"
      }
    ]
  })

  tags = local.common_tags
}

# ── CloudWatch Observability ──────────────────────────────────────────────
module "irsa_cloudwatch_observability" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.39"

  role_name = "${local.name_prefix}-cloudwatch-observability"

  attach_cloudwatch_observability_policy = true

  oidc_providers = {
    ex = {
      provider_arn               = local.oidc_provider_arn
      namespace_service_accounts = ["amazon-cloudwatch:cloudwatch-agent"]
    }
  }

  tags = local.common_tags
}

# ── Fluent Bit (for CloudWatch log shipping) ──────────────────────────────
module "irsa_fluent_bit" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.39"

  count     = var.enable_fluent_bit ? 1 : 0
  role_name = "${local.name_prefix}-fluent-bit"

  attach_cloudwatch_observability_policy = true

  oidc_providers = {
    ex = {
      provider_arn               = local.oidc_provider_arn
      namespace_service_accounts = ["logging:fluent-bit"]
    }
  }

  tags = local.common_tags
}
