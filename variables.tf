##############################################################################
# variables.tf
# Author : Ram
# Purpose: All input variables for the Production EKS Cluster
##############################################################################

# ── General ────────────────────────────────────────────────────────────────
variable "aws_region" {
  description = "AWS region where the EKS cluster will be deployed"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Deployment environment (prod | staging | dev)"
  type        = string
  default     = "prod"

  validation {
    condition     = contains(["prod", "staging", "dev"], var.environment)
    error_message = "environment must be prod, staging, or dev."
  }
}

variable "owner" {
  description = "Owner / team responsible for this infrastructure"
  type        = string
  default     = "Ram"
}

variable "project" {
  description = "Project / product name"
  type        = string
  default     = "platform"
}

variable "cost_center" {
  description = "Cost center tag for billing allocation"
  type        = string
  default     = "platform-engineering"
}

# ── VPC ────────────────────────────────────────────────────────────────────
variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for private subnets (one per AZ)"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for public subnets (one per AZ)"
  type        = list(string)
  default     = ["10.0.101.0/24", "10.0.102.0/24", "10.0.103.0/24"]
}

variable "intra_subnet_cidrs" {
  description = "CIDR blocks for intra (no NAT) subnets — used for EKS control-plane ENIs"
  type        = list(string)
  default     = ["10.0.201.0/24", "10.0.202.0/24", "10.0.203.0/24"]
}

variable "enable_nat_gateway" {
  description = "Create NAT gateways for private subnets"
  type        = bool
  default     = true
}

variable "single_nat_gateway" {
  description = "Use a single NAT gateway (cost saving for non-prod). Set false for HA prod."
  type        = bool
  default     = false
}

variable "enable_vpn_gateway" {
  description = "Attach a VPN gateway to the VPC"
  type        = bool
  default     = false
}

variable "enable_flow_logs" {
  description = "Enable VPC Flow Logs to CloudWatch"
  type        = bool
  default     = true
}

# ── EKS Cluster ────────────────────────────────────────────────────────────
variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
  default     = "ram-prod-eks"
}

variable "cluster_version" {
  description = "Kubernetes version for the EKS cluster"
  type        = string
  default     = "1.29"
}

variable "cluster_endpoint_public_access" {
  description = "Allow public access to the EKS API endpoint"
  type        = bool
  default     = true
}

variable "cluster_endpoint_public_access_cidrs" {
  description = "CIDRs allowed to reach the public EKS API endpoint"
  type        = list(string)
  default     = ["0.0.0.0/0"] # Restrict to your corporate IP in prod
}

variable "cluster_endpoint_private_access" {
  description = "Allow private (VPC-internal) access to the EKS API endpoint"
  type        = bool
  default     = true
}

variable "enable_cluster_encryption" {
  description = "Encrypt Kubernetes secrets with a customer-managed KMS key"
  type        = bool
  default     = true
}

variable "cluster_log_types" {
  description = "List of control-plane log types to send to CloudWatch"
  type        = list(string)
  default     = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
}

variable "cluster_log_retention_days" {
  description = "CloudWatch log retention in days for EKS control-plane logs"
  type        = number
  default     = 90
}

# ── Node Groups ─────────────────────────────────────────────────────────────
variable "node_groups" {
  description = "Map of managed node group configurations"
  type = map(object({
    instance_types = list(string)
    capacity_type  = string # ON_DEMAND | SPOT
    ami_type       = string
    min_size       = number
    max_size       = number
    desired_size   = number
    disk_size      = number
    labels         = map(string)
    taints = list(object({
      key    = string
      value  = string
      effect = string
    }))
  }))
  default = {
    system = {
      instance_types = ["m6i.xlarge", "m6a.xlarge", "m5.xlarge"]
      capacity_type  = "ON_DEMAND"
      ami_type       = "AL2_x86_64"
      min_size       = 2
      max_size       = 6
      desired_size   = 3
      disk_size      = 50
      labels = {
        role = "system"
        node-type = "on-demand"
      }
      taints = []
    }
    app_ondemand = {
      instance_types = ["m6i.2xlarge", "m6a.2xlarge", "m5.2xlarge"]
      capacity_type  = "ON_DEMAND"
      ami_type       = "AL2_x86_64"
      min_size       = 2
      max_size       = 20
      desired_size   = 3
      disk_size      = 100
      labels = {
        role = "app"
        node-type = "on-demand"
      }
      taints = []
    }
    app_spot = {
      instance_types = ["m6i.2xlarge", "m6a.2xlarge", "m5.2xlarge", "m4.2xlarge"]
      capacity_type  = "SPOT"
      ami_type       = "AL2_x86_64"
      min_size       = 0
      max_size       = 30
      desired_size   = 2
      disk_size      = 100
      labels = {
        role = "app"
        node-type = "spot"
      }
      taints = [{
        key    = "spot"
        value  = "true"
        effect = "NO_SCHEDULE"
      }]
    }
    gpu = {
      instance_types = ["g4dn.xlarge", "g4dn.2xlarge"]
      capacity_type  = "ON_DEMAND"
      ami_type       = "AL2_x86_64_GPU"
      min_size       = 0
      max_size       = 5
      desired_size   = 0
      disk_size      = 200
      labels = {
        role = "gpu"
        "nvidia.com/gpu" = "true"
      }
      taints = [{
        key    = "nvidia.com/gpu"
        value  = "true"
        effect = "NO_SCHEDULE"
      }]
    }
    monitoring = {
      instance_types = ["r6i.xlarge", "r6a.xlarge"]
      capacity_type  = "ON_DEMAND"
      ami_type       = "AL2_x86_64"
      min_size       = 1
      max_size       = 3
      desired_size   = 2
      disk_size      = 100
      labels = {
        role = "monitoring"
      }
      taints = [{
        key    = "monitoring"
        value  = "true"
        effect = "NO_SCHEDULE"
      }]
    }
  }
}

# ── Fargate ─────────────────────────────────────────────────────────────────
variable "fargate_profiles" {
  description = "Map of Fargate profile configurations"
  type = map(object({
    selectors = list(object({
      namespace = string
      labels    = optional(map(string), {})
    }))
  }))
  default = {
    kube_system = {
      selectors = [{
        namespace = "kube-system"
        labels    = { "app.kubernetes.io/name" = "coredns" }
      }]
    }
    serverless = {
      selectors = [{
        namespace = "serverless"
        labels    = {}
      }]
    }
  }
}

# ── Karpenter ───────────────────────────────────────────────────────────────
variable "enable_karpenter" {
  description = "Deploy Karpenter for intelligent node provisioning"
  type        = bool
  default     = true
}

variable "karpenter_version" {
  description = "Karpenter Helm chart version"
  type        = string
  default     = "0.37.0"
}

# ── EKS Add-ons ─────────────────────────────────────────────────────────────
variable "cluster_addons" {
  description = "EKS managed add-ons to install"
  type = map(object({
    addon_version               = optional(string)
    resolve_conflicts_on_create = optional(string, "OVERWRITE")
    resolve_conflicts_on_update = optional(string, "OVERWRITE")
    preserve                    = optional(bool, false)
    configuration_values        = optional(string)
  }))
  default = {
    coredns = {
      addon_version = "v1.11.1-eksbuild.9"
    }
    kube-proxy = {
      addon_version = "v1.29.3-eksbuild.2"
    }
    vpc-cni = {
      addon_version = "v1.18.1-eksbuild.3"
    }
    aws-ebs-csi-driver = {
      addon_version = "v1.30.0-eksbuild.1"
    }
    aws-efs-csi-driver = {
      addon_version = "v2.0.4-eksbuild.1"
    }
    amazon-cloudwatch-observability = {
      addon_version = "v1.7.0-eksbuild.1"
    }
    eks-pod-identity-agent = {
      addon_version = "v1.3.0-eksbuild.1"
    }
    snapshot-controller = {
      addon_version = "v7.0.2-eksbuild.1"
    }
    adot = {
      addon_version = "v0.92.1-eksbuild.2"
    }
  }
}

# ── Helm Releases ──────────────────────────────────────────────────────────
variable "enable_aws_load_balancer_controller" {
  type    = bool
  default = true
}

variable "enable_external_dns" {
  type    = bool
  default = true
}

variable "external_dns_domain_filters" {
  description = "Domain filters for ExternalDNS (your Route53 zones)"
  type        = list(string)
  default     = ["example.com"]
}

variable "enable_cert_manager" {
  type    = bool
  default = true
}

variable "enable_cluster_autoscaler" {
  type    = bool
  default = true
}

variable "enable_metrics_server" {
  type    = bool
  default = true
}

variable "enable_prometheus_stack" {
  description = "Deploy kube-prometheus-stack (Prometheus + Grafana + Alertmanager)"
  type        = bool
  default     = true
}

variable "enable_loki" {
  type    = bool
  default = true
}

variable "enable_tempo" {
  description = "Deploy Grafana Tempo for distributed tracing"
  type    = bool
  default = true
}

variable "enable_velero" {
  description = "Deploy Velero for cluster backup and restore"
  type        = bool
  default     = true
}

variable "velero_backup_bucket" {
  description = "S3 bucket name for Velero backups"
  type        = string
  default     = ""
}

variable "enable_secrets_store_csi" {
  description = "Deploy AWS Secrets Store CSI driver for Kubernetes"
  type        = bool
  default     = true
}

variable "enable_external_secrets" {
  description = "Deploy External Secrets Operator"
  type        = bool
  default     = true
}

variable "enable_argo_cd" {
  description = "Deploy ArgoCD for GitOps"
  type        = bool
  default     = true
}

variable "enable_argo_rollouts" {
  description = "Deploy Argo Rollouts for progressive delivery"
  type        = bool
  default     = true
}

variable "enable_ingress_nginx" {
  type    = bool
  default = true
}

variable "enable_falco" {
  description = "Deploy Falco for runtime security"
  type        = bool
  default     = true
}

variable "enable_opa_gatekeeper" {
  description = "Deploy OPA Gatekeeper for policy enforcement"
  type        = bool
  default     = true
}

variable "enable_kubecost" {
  description = "Deploy Kubecost for cost visibility"
  type        = bool
  default     = true
}

variable "enable_reloader" {
  description = "Deploy Reloader for automatic pod restarts on configmap/secret changes"
  type        = bool
  default     = true
}

variable "enable_node_termination_handler" {
  description = "Deploy AWS Node Termination Handler for Spot instance handling"
  type        = bool
  default     = true
}

variable "enable_fluent_bit" {
  description = "Deploy Fluent Bit as a DaemonSet for log shipping"
  type        = bool
  default     = true
}

# ── Networking / Security ──────────────────────────────────────────────────
variable "enable_network_policy" {
  description = "Enable Calico or AWS VPC CNI network policy engine"
  type        = bool
  default     = true
}

variable "enable_pod_security_standards" {
  description = "Apply PodSecurity admission labels to namespaces"
  type        = bool
  default     = true
}

variable "enable_guardduty" {
  description = "Enable GuardDuty EKS protection"
  type        = bool
  default     = true
}

variable "enable_inspector" {
  description = "Enable AWS Inspector for vulnerability scanning"
  type        = bool
  default     = true
}

variable "enable_security_hub" {
  description = "Enable AWS Security Hub for centralised findings"
  type        = bool
  default     = true
}

variable "allowed_cidr_blocks" {
  description = "Additional CIDRs to allow into the cluster SG"
  type        = list(string)
  default     = []
}

# ── Storage ────────────────────────────────────────────────────────────────
variable "enable_efs" {
  description = "Create an EFS file system for shared persistent storage"
  type        = bool
  default     = true
}

# ── ACM / TLS ──────────────────────────────────────────────────────────────
variable "acm_certificate_arn" {
  description = "ACM certificate ARN for ALB TLS termination"
  type        = string
  default     = ""
}

variable "route53_zone_id" {
  description = "Route53 hosted zone ID for ExternalDNS"
  type        = string
  default     = ""
}

# ── Access Entries (EKS Access Management) ──────────────────────────────────
variable "access_entries" {
  description = "Map of IAM principal ARNs and their EKS access policy assignments"
  type = map(object({
    principal_arn     = string
    policy_associations = map(object({
      policy_arn = string
      access_scope = object({
        type       = string
        namespaces = optional(list(string), [])
      })
    }))
  }))
  default = {}
}

# ── Additional Tags ────────────────────────────────────────────────────────
variable "tags" {
  description = "Additional tags to merge into all resources"
  type        = map(string)
  default     = {}
}
