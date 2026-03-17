##############################################################################
# environments/prod/terraform.tfvars
# Author : Ram
# Purpose: Production-specific variable overrides
##############################################################################

aws_region   = "us-east-1"
environment  = "prod"
owner        = "Ram"
project      = "platform"
cost_center  = "platform-engineering"

# ── Cluster ────────────────────────────────────────────────────────────────
cluster_name    = "ram-prod-eks"
cluster_version = "1.29"

# API endpoint — restrict to VPN/bastion IP in real prod
cluster_endpoint_public_access_cidrs = ["0.0.0.0/0"]
cluster_endpoint_private_access      = true

# ── VPC ────────────────────────────────────────────────────────────────────
vpc_cidr             = "10.0.0.0/16"
private_subnet_cidrs = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
public_subnet_cidrs  = ["10.0.101.0/24", "10.0.102.0/24", "10.0.103.0/24"]
intra_subnet_cidrs   = ["10.0.201.0/24", "10.0.202.0/24", "10.0.203.0/24"]
single_nat_gateway   = false  # HA: one NAT per AZ

# ── DNS / ACM ──────────────────────────────────────────────────────────────
external_dns_domain_filters = ["yourdomain.com"]
route53_zone_id             = "Z0123456789ABCDEFGHIJ"
acm_certificate_arn         = "arn:aws:acm:us-east-1:123456789012:certificate/abc-123"

# ── Security ───────────────────────────────────────────────────────────────
enable_cluster_encryption    = true
enable_guardduty             = true
enable_inspector             = true
enable_security_hub          = true
enable_pod_security_standards = true
enable_network_policy        = true

# ── Observability ──────────────────────────────────────────────────────────
enable_prometheus_stack = true
enable_loki             = true
enable_tempo            = true
enable_fluent_bit       = true

# ── GitOps / Delivery ──────────────────────────────────────────────────────
enable_argo_cd       = true
enable_argo_rollouts = true

# ── Autoscaling ────────────────────────────────────────────────────────────
enable_karpenter          = true
enable_cluster_autoscaler = true  # Acts as fallback to Karpenter

# ── Storage ────────────────────────────────────────────────────────────────
enable_efs = true

# ── Backup ─────────────────────────────────────────────────────────────────
enable_velero        = true
velero_backup_bucket = ""  # Auto-generated if empty

# ── Additional Tags ────────────────────────────────────────────────────────
tags = {
  "DataClassification" = "confidential"
  "Compliance"         = "soc2"
  "BusinessUnit"       = "engineering"
}
