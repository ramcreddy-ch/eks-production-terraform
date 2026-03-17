##############################################################################
# outputs.tf
# Author : Ram
# Purpose: Key outputs for use by other stacks, CI/CD, and operations
##############################################################################

# ── VPC ──────────────────────────────────────────────────────────────────
output "vpc_id" {
  description = "VPC ID"
  value       = module.vpc.vpc_id
}

output "private_subnets" {
  description = "List of private subnet IDs"
  value       = module.vpc.private_subnets
}

output "public_subnets" {
  description = "List of public subnet IDs"
  value       = module.vpc.public_subnets
}

output "intra_subnets" {
  description = "List of intra subnet IDs (control-plane)"
  value       = module.vpc.intra_subnets
}

output "vpc_cidr" {
  description = "VPC CIDR block"
  value       = module.vpc.vpc_cidr_block
}

# ── EKS Cluster ──────────────────────────────────────────────────────────
output "cluster_name" {
  description = "EKS Cluster name"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS API server endpoint"
  value       = module.eks.cluster_endpoint
  sensitive   = true
}

output "cluster_version" {
  description = "Kubernetes version of the cluster"
  value       = module.eks.cluster_version
}

output "cluster_certificate_authority_data" {
  description = "Base64-encoded certificate authority data"
  value       = module.eks.cluster_certificate_authority_data
  sensitive   = true
}

output "cluster_iam_role_arn" {
  description = "IAM role ARN of the EKS cluster"
  value       = module.eks.cluster_iam_role_arn
}

output "oidc_provider_arn" {
  description = "OIDC provider ARN for IRSA"
  value       = module.eks.oidc_provider_arn
}

output "oidc_provider_url" {
  description = "OIDC provider URL"
  value       = module.eks.cluster_oidc_issuer_url
}

output "node_security_group_id" {
  description = "Security group ID attached to worker nodes"
  value       = module.eks.node_security_group_id
}

output "cluster_security_group_id" {
  description = "Cluster control-plane security group ID"
  value       = module.eks.cluster_security_group_id
}

# ── Node Groups ──────────────────────────────────────────────────────────
output "eks_managed_node_groups" {
  description = "Map of managed node group attributes"
  value       = module.eks.eks_managed_node_groups
}

output "fargate_profiles" {
  description = "Map of Fargate profile attributes"
  value       = module.eks.fargate_profiles
}

# ── KMS ──────────────────────────────────────────────────────────────────
output "eks_kms_key_arn" {
  description = "KMS key ARN used for EKS secrets encryption"
  value       = var.enable_cluster_encryption ? aws_kms_key.eks[0].arn : null
}

# ── IRSA Role ARNs ────────────────────────────────────────────────────────
output "irsa_aws_load_balancer_controller_arn" {
  value = module.irsa_aws_load_balancer_controller.iam_role_arn
}

output "irsa_external_dns_arn" {
  value = module.irsa_external_dns.iam_role_arn
}

output "irsa_cert_manager_arn" {
  value = module.irsa_cert_manager.iam_role_arn
}

output "irsa_cluster_autoscaler_arn" {
  value = module.irsa_cluster_autoscaler.iam_role_arn
}

output "irsa_ebs_csi_driver_arn" {
  value = module.irsa_ebs_csi_driver.iam_role_arn
}

output "irsa_efs_csi_driver_arn" {
  value = module.irsa_efs_csi_driver.iam_role_arn
}

output "irsa_karpenter_arn" {
  value = module.irsa_karpenter.iam_role_arn
}

output "irsa_velero_arn" {
  value = var.enable_velero ? module.irsa_velero[0].iam_role_arn : null
}

# ── EFS ──────────────────────────────────────────────────────────────────
output "efs_id" {
  description = "EFS file system ID"
  value       = var.enable_efs ? aws_efs_file_system.eks[0].id : null
}

output "efs_arn" {
  description = "EFS file system ARN"
  value       = var.enable_efs ? aws_efs_file_system.eks[0].arn : null
}

# ── Karpenter ─────────────────────────────────────────────────────────────
output "karpenter_sqs_queue_url" {
  description = "SQS queue URL for Karpenter spot interruption"
  value       = var.enable_karpenter ? aws_sqs_queue.karpenter[0].url : null
}

# ── Velero ────────────────────────────────────────────────────────────────
output "velero_backup_bucket" {
  description = "S3 bucket name for Velero backups"
  value       = var.enable_velero ? local.velero_bucket : null
}

# ── Helper commands ───────────────────────────────────────────────────────
output "configure_kubectl" {
  description = "Run this to configure kubectl"
  value       = "aws eks update-kubeconfig --name ${module.eks.cluster_name} --region ${var.aws_region}"
}
