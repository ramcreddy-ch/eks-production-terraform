##############################################################################
# locals.tf
# Author : Ram
# Purpose: Computed values shared across all resources
##############################################################################

data "aws_caller_identity" "current" {}
data "aws_availability_zones" "available" {
  state = "available"
}
data "aws_partition" "current" {}
data "aws_region" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
  region     = data.aws_region.current.name
  azs        = slice(data.aws_availability_zones.available.names, 0, 3)

  # ── Tags ──────────────────────────────────────────────────────────────────
  common_tags = merge(
    {
      Environment     = var.environment
      Project         = var.project
      Owner           = var.owner
      ManagedBy       = "Terraform"
      CostCenter      = var.cost_center
      ClusterName     = var.cluster_name
      "CreatedBy"     = "Ram"
      "GitRepo"       = "github.com/ram/${var.project}-eks-terraform"
    },
    var.tags
  )

  # ── Naming conventions ────────────────────────────────────────────────────
  name_prefix = "${var.cluster_name}-${var.environment}"

  # ── OIDC ──────────────────────────────────────────────────────────────────
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.cluster_oidc_issuer_url

  # ── Velero bucket fallback ────────────────────────────────────────────────
  velero_bucket = var.velero_backup_bucket != "" ? var.velero_backup_bucket : "${local.name_prefix}-velero-backups-${local.account_id}"

  # ── EKS node IAM role ────────────────────────────────────────────────────
  node_iam_role_arn = module.eks.eks_managed_node_groups["system"].iam_role_arn
}
