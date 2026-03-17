##############################################################################
# security.tf
# Author : Ram
# Purpose: Pod Security Standards, Network Policies, OPA Gatekeeper
#          constraints, RBAC helpers
##############################################################################

# ── Pod Security Standards (PSS) namespace labels ────────────────────────
locals {
  pss_namespaces = {
    "default"       = "baseline"
    "kube-system"   = "privileged"
    "monitoring"    = "baseline"
    "logging"       = "baseline"
    "ingress-nginx" = "privileged"
    "falco"         = "privileged"
  }
}

resource "kubernetes_labels" "pod_security_standard" {
  for_each    = var.enable_pod_security_standards ? local.pss_namespaces : {}
  api_version = "v1"
  kind        = "Namespace"

  metadata {
    name = each.key
  }

  labels = {
    "pod-security.kubernetes.io/enforce"         = each.value
    "pod-security.kubernetes.io/enforce-version" = "latest"
    "pod-security.kubernetes.io/warn"            = each.value
    "pod-security.kubernetes.io/warn-version"    = "latest"
    "pod-security.kubernetes.io/audit"           = each.value
    "pod-security.kubernetes.io/audit-version"   = "latest"
  }

  depends_on = [module.eks, kubernetes_namespace.namespaces]
}

# ── Network Policies — deny-all default, then allow-necessary ─────────────
resource "kubernetes_network_policy" "deny_all_ingress" {
  for_each = toset(["default", "monitoring", "logging", "argocd", "external-secrets", "velero"])

  metadata {
    name      = "deny-all-ingress"
    namespace = each.key
  }

  spec {
    pod_selector {}

    policy_types = ["Ingress"]
  }

  depends_on = [module.eks, kubernetes_namespace.namespaces]
}

resource "kubernetes_network_policy" "deny_all_egress" {
  for_each = toset(["default"])

  metadata {
    name      = "deny-all-egress"
    namespace = each.key
  }

  spec {
    pod_selector {}

    policy_types = ["Egress"]
  }

  depends_on = [module.eks]
}

resource "kubernetes_network_policy" "allow_dns_egress" {
  for_each = toset(["default", "monitoring", "logging"])

  metadata {
    name      = "allow-dns-egress"
    namespace = each.key
  }

  spec {
    pod_selector {}

    policy_types = ["Egress"]

    egress {
      ports {
        port     = "53"
        protocol = "UDP"
      }
      ports {
        port     = "53"
        protocol = "TCP"
      }
    }
  }

  depends_on = [module.eks, kubernetes_namespace.namespaces]
}

# ── OPA Gatekeeper Constraints ─────────────────────────────────────────────

# ConstraintTemplate: Required labels
resource "kubectl_manifest" "constraint_template_required_labels" {
  count = var.enable_opa_gatekeeper ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "templates.gatekeeper.sh/v1"
    kind       = "ConstraintTemplate"
    metadata   = { name = "k8srequiredlabels" }
    spec = {
      crd = {
        spec = {
          names = { kind = "K8sRequiredLabels" }
          validation = {
            openAPIV3Schema = {
              type = "object"
              properties = {
                labels = {
                  type  = "array"
                  items = { type = "string" }
                }
              }
            }
          }
        }
      }
      targets = [{
        target = "admission.k8s.gatekeeper.sh"
        rego   = <<-REGO
          package k8srequiredlabels
          violation[{"msg": msg}] {
            provided := {label | input.review.object.metadata.labels[label]}
            required := {label | label := input.parameters.labels[_]}
            missing := required - provided
            count(missing) > 0
            msg := sprintf("missing required labels: %v", [missing])
          }
        REGO
      }]
    }
  })

  depends_on = [helm_release.opa_gatekeeper]
}

# Constraint: Enforce app.kubernetes.io/name label on all Deployments
resource "kubectl_manifest" "constraint_required_labels_deployment" {
  count = var.enable_opa_gatekeeper ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "constraints.gatekeeper.sh/v1beta1"
    kind       = "K8sRequiredLabels"
    metadata   = { name = "deployment-required-labels" }
    spec = {
      match = {
        kinds = [{ apiGroups = ["apps"], kinds = ["Deployment"] }]
      }
      parameters = {
        labels = ["app.kubernetes.io/name", "app.kubernetes.io/version"]
      }
    }
  })

  depends_on = [kubectl_manifest.constraint_template_required_labels]
}

# ConstraintTemplate: Block privileged containers
resource "kubectl_manifest" "constraint_template_no_privileged" {
  count = var.enable_opa_gatekeeper ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "templates.gatekeeper.sh/v1"
    kind       = "ConstraintTemplate"
    metadata   = { name = "k8snoprivilegedcontainers" }
    spec = {
      crd = {
        spec = {
          names = { kind = "K8sNoPrivilegedContainers" }
        }
      }
      targets = [{
        target = "admission.k8s.gatekeeper.sh"
        rego   = <<-REGO
          package k8snoprivilegedcontainers
          violation[{"msg": msg}] {
            c := input_containers[_]
            c.securityContext.privileged
            msg := sprintf("container <%v> is privileged", [c.name])
          }
          input_containers[c] {
            c := input.review.object.spec.containers[_]
          }
          input_containers[c] {
            c := input.review.object.spec.initContainers[_]
          }
        REGO
      }]
    }
  })

  depends_on = [helm_release.opa_gatekeeper]
}

resource "kubectl_manifest" "constraint_no_privileged" {
  count = var.enable_opa_gatekeeper ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "constraints.gatekeeper.sh/v1beta1"
    kind       = "K8sNoPrivilegedContainers"
    metadata   = { name = "no-privileged-containers" }
    spec = {
      match = {
        kinds = [{ apiGroups = [""], kinds = ["Pod"] }]
        excludedNamespaces = ["kube-system", "falco", "ingress-nginx"]
      }
    }
  })

  depends_on = [kubectl_manifest.constraint_template_no_privileged]
}

# ConstraintTemplate: Require resource limits
resource "kubectl_manifest" "constraint_template_resource_limits" {
  count = var.enable_opa_gatekeeper ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "templates.gatekeeper.sh/v1"
    kind       = "ConstraintTemplate"
    metadata   = { name = "k8scontainerlimits" }
    spec = {
      crd = {
        spec = {
          names = { kind = "K8sContainerLimits" }
        }
      }
      targets = [{
        target = "admission.k8s.gatekeeper.sh"
        rego   = <<-REGO
          package k8scontainerlimits
          violation[{"msg": msg}] {
            container := input.review.object.spec.containers[_]
            not container.resources.limits.cpu
            msg := sprintf("container <%v> has no CPU limit", [container.name])
          }
          violation[{"msg": msg}] {
            container := input.review.object.spec.containers[_]
            not container.resources.limits.memory
            msg := sprintf("container <%v> has no memory limit", [container.name])
          }
        REGO
      }]
    }
  })

  depends_on = [helm_release.opa_gatekeeper]
}

resource "kubectl_manifest" "constraint_resource_limits" {
  count = var.enable_opa_gatekeeper ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "constraints.gatekeeper.sh/v1beta1"
    kind       = "K8sContainerLimits"
    metadata   = { name = "require-resource-limits" }
    spec = {
      enforcementAction = "warn"
      match = {
        kinds             = [{ apiGroups = [""], kinds = ["Pod"] }]
        excludedNamespaces = ["kube-system"]
      }
    }
  })

  depends_on = [kubectl_manifest.constraint_template_resource_limits]
}

# ── PodDisruptionBudgets for critical system components ───────────────────
resource "kubernetes_pod_disruption_budget_v1" "coredns" {
  metadata {
    name      = "coredns-pdb"
    namespace = "kube-system"
  }
  spec {
    min_available = "2"
    selector {
      match_labels = { "k8s-app" = "kube-dns" }
    }
  }
  depends_on = [module.eks]
}

# ── Read-only ClusterRole for developers ─────────────────────────────────
resource "kubernetes_cluster_role" "developer_read_only" {
  metadata {
    name = "developer-read-only"
    labels = {
      "rbac.authorization.k8s.io/aggregate-to-view" = "true"
    }
  }

  rule {
    api_groups = [""]
    resources  = ["pods", "services", "configmaps", "events", "namespaces"]
    verbs      = ["get", "list", "watch"]
  }

  rule {
    api_groups = ["apps"]
    resources  = ["deployments", "replicasets", "statefulsets", "daemonsets"]
    verbs      = ["get", "list", "watch"]
  }

  rule {
    api_groups = ["batch"]
    resources  = ["jobs", "cronjobs"]
    verbs      = ["get", "list", "watch"]
  }

  depends_on = [module.eks]
}

# ── Velero S3 Bucket ──────────────────────────────────────────────────────
resource "aws_s3_bucket" "velero" {
  count  = var.enable_velero ? 1 : 0
  bucket = local.velero_bucket

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-velero-backups" })
}

resource "aws_s3_bucket_versioning" "velero" {
  count  = var.enable_velero ? 1 : 0
  bucket = aws_s3_bucket.velero[0].id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "velero" {
  count  = var.enable_velero ? 1 : 0
  bucket = aws_s3_bucket.velero[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.enable_cluster_encryption ? aws_kms_key.eks[0].arn : null
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "velero" {
  count  = var.enable_velero ? 1 : 0
  bucket = aws_s3_bucket.velero[0].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "velero" {
  count  = var.enable_velero ? 1 : 0
  bucket = aws_s3_bucket.velero[0].id

  rule {
    id     = "expire-old-backups"
    status = "Enabled"

    filter { prefix = "" }

    expiration            { days = 90 }
    abort_incomplete_multipart_upload { days_after_initiation = 7 }

    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }
    transition {
      days          = 60
      storage_class = "GLACIER"
    }
  }
}
