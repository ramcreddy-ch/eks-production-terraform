##############################################################################
# helm.tf
# Author : Ram
# Purpose: All Helm chart deployments — observability, GitOps, security,
#          networking, cost, and reliability tooling
##############################################################################

# ── Namespaces ─────────────────────────────────────────────────────────────
resource "kubernetes_namespace" "namespaces" {
  for_each = toset([
    "monitoring",
    "logging",
    "cert-manager",
    "external-dns",
    "ingress-nginx",
    "argocd",
    "argo-rollouts",
    "external-secrets",
    "velero",
    "falco",
    "gatekeeper-system",
    "kubecost",
    "reloader",
    "keda",
    "serverless",
  ])

  metadata {
    name = each.key
    labels = {
      "app.kubernetes.io/managed-by" = "Terraform"
    }
  }

  depends_on = [module.eks]
}

# ── AWS Load Balancer Controller ──────────────────────────────────────────
resource "helm_release" "aws_load_balancer_controller" {
  count      = var.enable_aws_load_balancer_controller ? 1 : 0
  name       = "aws-load-balancer-controller"
  namespace  = "kube-system"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = "1.8.1"

  values = [yamlencode({
    clusterName = var.cluster_name
    serviceAccount = {
      annotations = {
        "eks.amazonaws.com/role-arn" = module.irsa_aws_load_balancer_controller.iam_role_arn
      }
    }
    replicaCount = 2
    podDisruptionBudget = { maxUnavailable = 1 }
    resources = {
      requests = { cpu = "100m", memory = "128Mi" }
      limits   = { cpu = "200m", memory = "256Mi" }
    }
    topologySpreadConstraints = [{
      maxSkew           = 1
      topologyKey       = "topology.kubernetes.io/zone"
      whenUnsatisfiable = "DoNotSchedule"
    }]
    enableShield            = false
    enableWaf               = false
    enableWafv2             = true
    enableBackendSecurityGroup = true
    defaultSSLPolicy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  })]

  depends_on = [module.eks, module.irsa_aws_load_balancer_controller]
}

# ── External DNS ──────────────────────────────────────────────────────────
resource "helm_release" "external_dns" {
  count      = var.enable_external_dns ? 1 : 0
  name       = "external-dns"
  namespace  = kubernetes_namespace.namespaces["external-dns"].metadata[0].name
  repository = "https://kubernetes-sigs.github.io/external-dns/"
  chart      = "external-dns"
  version    = "1.14.4"

  values = [yamlencode({
    serviceAccount = {
      annotations = {
        "eks.amazonaws.com/role-arn" = module.irsa_external_dns.iam_role_arn
      }
    }
    provider      = "aws"
    domainFilters = var.external_dns_domain_filters
    policy        = "sync"
    aws = {
      region = var.aws_region
    }
    resources = {
      requests = { cpu = "50m", memory = "64Mi" }
      limits   = { cpu = "100m", memory = "128Mi" }
    }
  })]

  depends_on = [module.eks, module.irsa_external_dns]
}

# ── Cert Manager ──────────────────────────────────────────────────────────
resource "helm_release" "cert_manager" {
  count      = var.enable_cert_manager ? 1 : 0
  name       = "cert-manager"
  namespace  = kubernetes_namespace.namespaces["cert-manager"].metadata[0].name
  repository = "https://charts.jetstack.io"
  chart      = "cert-manager"
  version    = "v1.15.0"

  values = [yamlencode({
    installCRDs = true
    serviceAccount = {
      annotations = {
        "eks.amazonaws.com/role-arn" = module.irsa_cert_manager.iam_role_arn
      }
    }
    replicaCount = 2
    resources = {
      requests = { cpu = "50m", memory = "64Mi" }
      limits   = { cpu = "200m", memory = "256Mi" }
    }
    webhook = {
      replicaCount = 2
    }
    cainjector = {
      replicaCount = 2
    }
    podDisruptionBudget = {
      enabled        = true
      maxUnavailable = 1
    }
    prometheus = {
      enabled = var.enable_prometheus_stack
      servicemonitor = { enabled = var.enable_prometheus_stack }
    }
  })]

  depends_on = [module.eks, module.irsa_cert_manager]
}

# ── NGINX Ingress Controller ───────────────────────────────────────────────
resource "helm_release" "ingress_nginx" {
  count      = var.enable_ingress_nginx ? 1 : 0
  name       = "ingress-nginx"
  namespace  = kubernetes_namespace.namespaces["ingress-nginx"].metadata[0].name
  repository = "https://kubernetes.github.io/ingress-nginx"
  chart      = "ingress-nginx"
  version    = "4.10.1"

  values = [yamlencode({
    controller = {
      replicaCount = 2
      service = {
        type = "LoadBalancer"
        annotations = {
          "service.beta.kubernetes.io/aws-load-balancer-type"            = "external"
          "service.beta.kubernetes.io/aws-load-balancer-nlb-target-type" = "ip"
          "service.beta.kubernetes.io/aws-load-balancer-scheme"          = "internet-facing"
          "service.beta.kubernetes.io/aws-load-balancer-cross-zone-load-balancing-enabled" = "true"
        }
      }
      resources = {
        requests = { cpu = "100m", memory = "128Mi" }
        limits   = { cpu = "500m", memory = "512Mi" }
      }
      autoscaling = {
        enabled                        = true
        minReplicas                    = 2
        maxReplicas                    = 10
        targetCPUUtilizationPercentage = 70
      }
      metrics = {
        enabled = true
        serviceMonitor = { enabled = var.enable_prometheus_stack }
      }
      podDisruptionBudget = {
        enabled = true
        minAvailable = 1
      }
      topologySpreadConstraints = [{
        maxSkew           = 1
        topologyKey       = "topology.kubernetes.io/zone"
        whenUnsatisfiable = "DoNotSchedule"
      }]
      config = {
        use-forwarded-headers   = "true"
        compute-full-forwarded-for = "true"
        use-proxy-protocol      = "false"
        ssl-protocols           = "TLSv1.2 TLSv1.3"
        ssl-ciphers             = "ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384"
      }
    }
  })]

  depends_on = [helm_release.aws_load_balancer_controller]
}

# ── Cluster Autoscaler ────────────────────────────────────────────────────
resource "helm_release" "cluster_autoscaler" {
  count      = var.enable_cluster_autoscaler ? 1 : 0
  name       = "cluster-autoscaler"
  namespace  = "kube-system"
  repository = "https://kubernetes.github.io/autoscaler"
  chart      = "cluster-autoscaler"
  version    = "9.36.0"

  values = [yamlencode({
    autoDiscovery = {
      clusterName = var.cluster_name
    }
    awsRegion = var.aws_region
    rbac = {
      serviceAccount = {
        annotations = {
          "eks.amazonaws.com/role-arn" = module.irsa_cluster_autoscaler.iam_role_arn
        }
      }
    }
    extraArgs = {
      balance-similar-node-groups    = true
      skip-nodes-with-system-pods    = false
      skip-nodes-with-local-storage  = false
      expander                       = "least-waste"
      scale-down-delay-after-add     = "5m"
      scale-down-unneeded-time       = "5m"
    }
    replicaCount = 2
    resources = {
      requests = { cpu = "100m", memory = "300Mi" }
      limits   = { cpu = "200m", memory = "600Mi" }
    }
    podDisruptionBudget = {
      maxUnavailable = 1
    }
    serviceMonitor = {
      enabled = var.enable_prometheus_stack
    }
  })]

  depends_on = [module.eks, module.irsa_cluster_autoscaler]
}

# ── Metrics Server ────────────────────────────────────────────────────────
resource "helm_release" "metrics_server" {
  count      = var.enable_metrics_server ? 1 : 0
  name       = "metrics-server"
  namespace  = "kube-system"
  repository = "https://kubernetes-sigs.github.io/metrics-server/"
  chart      = "metrics-server"
  version    = "3.12.1"

  values = [yamlencode({
    replicas = 2
    args     = ["--cert-dir=/tmp", "--kubelet-preferred-address-types=InternalIP"]
    resources = {
      requests = { cpu = "50m", memory = "64Mi" }
      limits   = { cpu = "200m", memory = "256Mi" }
    }
    podDisruptionBudget = {
      enabled        = true
      maxUnavailable = 1
    }
  })]

  depends_on = [module.eks]
}

# ── kube-prometheus-stack ─────────────────────────────────────────────────
resource "helm_release" "kube_prometheus_stack" {
  count      = var.enable_prometheus_stack ? 1 : 0
  name       = "kube-prometheus-stack"
  namespace  = kubernetes_namespace.namespaces["monitoring"].metadata[0].name
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "kube-prometheus-stack"
  version    = "60.1.0"
  timeout    = 600

  values = [yamlencode({
    nameOverride = "prometheus"

    alertmanager = {
      enabled      = true
      replicaCount = 2
      alertmanagerSpec = {
        storage = {
          volumeClaimTemplate = {
            spec = {
              storageClassName = "gp3"
              resources = { requests = { storage = "10Gi" } }
            }
          }
        }
      }
    }

    grafana = {
      enabled          = true
      adminPassword    = "change-me-in-prod" # Use ESO / Vault in real usage
      replicas         = 2
      persistence = {
        enabled          = true
        storageClassName = "gp3"
        size             = "20Gi"
      }
      ingress = {
        enabled          = false # Expose via ArgoCD or separate ingress resource
      }
      grafana_ini = {
        server = { root_url = "https://grafana.example.com" }
        auth_generic_oauth = {
          enabled = false # Enable with SSO
        }
      }
      additionalDataSources = [
        {
          name = "Loki"
          type = "loki"
          url  = "http://loki-gateway.logging.svc.cluster.local"
          access = "proxy"
        },
        {
          name = "Tempo"
          type = "tempo"
          url  = "http://tempo.monitoring.svc.cluster.local:3100"
          access = "proxy"
        }
      ]
    }

    prometheus = {
      prometheusSpec = {
        replicas       = 2
        retention      = "30d"
        retentionSize  = "40GB"
        storageSpec = {
          volumeClaimTemplate = {
            spec = {
              storageClassName = "gp3"
              resources = { requests = { storage = "50Gi" } }
            }
          }
        }
        resources = {
          requests = { cpu = "200m", memory = "1Gi" }
          limits   = { cpu = "1", memory = "4Gi" }
        }
        podMonitorSelectorNilUsesHelmValues  = false
        serviceMonitorSelectorNilUsesHelmValues = false
        ruleSelectorNilUsesHelmValues        = false
      }
    }

    nodeExporter = {
      enabled = true
    }

    kubeStateMetrics = {
      enabled = true
    }
  })]

  depends_on = [module.eks, kubernetes_storage_class.gp3]
}

# ── Loki Stack ────────────────────────────────────────────────────────────
resource "helm_release" "loki" {
  count      = var.enable_loki ? 1 : 0
  name       = "loki"
  namespace  = kubernetes_namespace.namespaces["logging"].metadata[0].name
  repository = "https://grafana.github.io/helm-charts"
  chart      = "loki"
  version    = "6.6.2"

  values = [yamlencode({
    loki = {
      auth_enabled = false
      commonConfig = {
        replication_factor = 1
      }
      storage = {
        type = "s3"
        s3 = {
          region = var.aws_region
          bucketnames = "${local.name_prefix}-loki-logs"
        }
      }
    }
    deploymentMode = "SimpleScalable"

    backend = {
      replicas = 2
      persistence = {
        storageClass = "gp3"
        size         = "10Gi"
      }
    }

    read = {
      replicas = 2
      persistence = {
        storageClass = "gp3"
        size         = "10Gi"
      }
    }

    write = {
      replicas = 2
      persistence = {
        storageClass = "gp3"
        size         = "10Gi"
      }
    }

    monitoring = {
      serviceMonitor = { enabled = var.enable_prometheus_stack }
    }
  })]

  depends_on = [module.eks, kubernetes_storage_class.gp3]
}

# ── Grafana Tempo ─────────────────────────────────────────────────────────
resource "helm_release" "tempo" {
  count      = var.enable_tempo ? 1 : 0
  name       = "tempo"
  namespace  = kubernetes_namespace.namespaces["monitoring"].metadata[0].name
  repository = "https://grafana.github.io/helm-charts"
  chart      = "tempo-distributed"
  version    = "1.10.0"

  values = [yamlencode({
    storage = {
      trace = {
        backend = "s3"
        s3 = {
          bucket = "${local.name_prefix}-tempo-traces"
          region = var.aws_region
        }
      }
    }
    serviceMonitor = {
      enabled = var.enable_prometheus_stack
    }
  })]

  depends_on = [module.eks]
}

# ── Fluent Bit ────────────────────────────────────────────────────────────
resource "helm_release" "fluent_bit" {
  count      = var.enable_fluent_bit ? 1 : 0
  name       = "fluent-bit"
  namespace  = kubernetes_namespace.namespaces["logging"].metadata[0].name
  repository = "https://fluent.github.io/helm-charts"
  chart      = "fluent-bit"
  version    = "0.46.7"

  values = [yamlencode({
    serviceAccount = {
      annotations = {
        "eks.amazonaws.com/role-arn" = module.irsa_fluent_bit[0].iam_role_arn
      }
    }
    config = {
      outputs = <<-EOT
        [OUTPUT]
            Name                cloudwatch_logs
            Match               kube.*
            region              ${var.aws_region}
            log_group_name      /aws/eks/${var.cluster_name}/containers
            log_stream_prefix   fluentbit-
            auto_create_group   On
            extra_user_agent    container-insights

        [OUTPUT]
            Name  loki
            Match kube.*
            Host  loki-gateway.logging.svc.cluster.local
            Port  80
            Labels job=fluent-bit
      EOT
    }
    resources = {
      requests = { cpu = "50m", memory = "64Mi" }
      limits   = { cpu = "200m", memory = "256Mi" }
    }
    serviceMonitor = {
      enabled = var.enable_prometheus_stack
    }
    tolerations = [{
      operator = "Exists"
    }]
  })]

  depends_on = [module.eks, helm_release.loki]
}

# ── ArgoCD ────────────────────────────────────────────────────────────────
resource "helm_release" "argocd" {
  count      = var.enable_argo_cd ? 1 : 0
  name       = "argo-cd"
  namespace  = kubernetes_namespace.namespaces["argocd"].metadata[0].name
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = "7.2.0"

  values = [yamlencode({
    global = {
      logging = {
        level  = "info"
        format = "json"
      }
    }

    server = {
      replicas = 2
      metrics = {
        enabled = true
        serviceMonitor = { enabled = var.enable_prometheus_stack }
      }
    }

    repoServer = {
      replicas = 2
      metrics = {
        enabled = true
        serviceMonitor = { enabled = var.enable_prometheus_stack }
      }
    }

    applicationSet = {
      replicaCount = 2
    }

    configs = {
      params = {
        "server.insecure"         = true
        "server.enable.gzip"      = true
        "reposerver.parallelism.limit" = 10
      }
    }
  })]

  depends_on = [module.eks]
}

# ── Argo Rollouts ─────────────────────────────────────────────────────────
resource "helm_release" "argo_rollouts" {
  count      = var.enable_argo_rollouts ? 1 : 0
  name       = "argo-rollouts"
  namespace  = kubernetes_namespace.namespaces["argo-rollouts"].metadata[0].name
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-rollouts"
  version    = "2.37.3"

  values = [yamlencode({
    installCRDs = true
    controller = {
      replicas = 2
      metrics = {
        enabled = true
        serviceMonitor = { enabled = var.enable_prometheus_stack }
      }
    }
  })]

  depends_on = [module.eks]
}

# ── Velero ────────────────────────────────────────────────────────────────
resource "helm_release" "velero" {
  count      = var.enable_velero ? 1 : 0
  name       = "velero"
  namespace  = kubernetes_namespace.namespaces["velero"].metadata[0].name
  repository = "https://vmware-tanzu.github.io/helm-charts"
  chart      = "velero"
  version    = "7.1.0"

  values = [yamlencode({
    initContainers = [{
      name            = "velero-plugin-for-aws"
      image           = "velero/velero-plugin-for-aws:v1.10.0"
      volumeMounts    = [{ mountPath = "/target", name = "plugins" }]
    }]

    credentials = {
      useSecret = false
    }

    serviceAccount = {
      server = {
        annotations = {
          "eks.amazonaws.com/role-arn" = module.irsa_velero[0].iam_role_arn
        }
      }
    }

    configuration = {
      backupStorageLocation = [{
        provider = "aws"
        bucket   = local.velero_bucket
        config = {
          region = var.aws_region
        }
        default = true
      }]
      volumeSnapshotLocation = [{
        provider = "aws"
        config = {
          region = var.aws_region
        }
      }]
    }

    schedules = {
      daily-backup = {
        schedule = "0 2 * * *"
        template = {
          ttl              = "720h"
          includedNamespaces = ["*"]
          snapshotVolumes    = true
          storageLocation    = "default"
        }
      }
    }

    metrics = {
      enabled = true
      serviceMonitor = { enabled = var.enable_prometheus_stack }
    }
  })]

  depends_on = [module.eks, module.irsa_velero]
}

# ── External Secrets Operator ──────────────────────────────────────────────
resource "helm_release" "external_secrets" {
  count      = var.enable_external_secrets ? 1 : 0
  name       = "external-secrets"
  namespace  = kubernetes_namespace.namespaces["external-secrets"].metadata[0].name
  repository = "https://charts.external-secrets.io"
  chart      = "external-secrets"
  version    = "0.9.19"

  values = [yamlencode({
    installCRDs = true
    serviceAccount = {
      annotations = {
        "eks.amazonaws.com/role-arn" = module.irsa_external_secrets[0].iam_role_arn
      }
    }
    replicaCount = 2
    serviceMonitor = {
      enabled = var.enable_prometheus_stack
    }
  })]

  depends_on = [module.eks, module.irsa_external_secrets]
}

# ── AWS Secrets Store CSI Driver ───────────────────────────────────────────
resource "helm_release" "secrets_store_csi" {
  count      = var.enable_secrets_store_csi ? 1 : 0
  name       = "secrets-store-csi-driver"
  namespace  = "kube-system"
  repository = "https://kubernetes-sigs.github.io/secrets-store-csi-driver/charts"
  chart      = "secrets-store-csi-driver"
  version    = "1.4.3"

  values = [yamlencode({
    syncSecret = { enabled = true }
    enableSecretRotation = true
    rotationPollInterval = "2m"
  })]

  depends_on = [module.eks]
}

resource "helm_release" "secrets_store_csi_aws_provider" {
  count      = var.enable_secrets_store_csi ? 1 : 0
  name       = "secrets-store-csi-driver-provider-aws"
  namespace  = "kube-system"
  repository = "https://aws.github.io/secrets-store-csi-driver-provider-aws"
  chart      = "secrets-store-csi-driver-provider-aws"
  version    = "0.3.9"

  depends_on = [helm_release.secrets_store_csi]
}

# ── Falco — Runtime Security ──────────────────────────────────────────────
resource "helm_release" "falco" {
  count      = var.enable_falco ? 1 : 0
  name       = "falco"
  namespace  = kubernetes_namespace.namespaces["falco"].metadata[0].name
  repository = "https://falcosecurity.github.io/charts"
  chart      = "falco"
  version    = "4.6.0"

  values = [yamlencode({
    driver = {
      kind = "modern_ebpf"
    }
    collectors = {
      kubernetes = { enabled = true }
    }
    falco = {
      grpc         = { enabled = true }
      grpc_output  = { enabled = true }
    }
    metrics = {
      enabled        = true
      interval       = "1h"
      output_rule    = true
      rules_counters = true
    }
    tolerations = [{
      operator = "Exists"
    }]
  })]

  depends_on = [module.eks]
}

# ── OPA Gatekeeper ────────────────────────────────────────────────────────
resource "helm_release" "opa_gatekeeper" {
  count      = var.enable_opa_gatekeeper ? 1 : 0
  name       = "gatekeeper"
  namespace  = kubernetes_namespace.namespaces["gatekeeper-system"].metadata[0].name
  repository = "https://open-policy-agent.github.io/gatekeeper/charts"
  chart      = "gatekeeper"
  version    = "3.16.3"

  values = [yamlencode({
    replicaCount = 2
    controllerManager = {
      resources = {
        requests = { cpu = "100m", memory = "256Mi" }
        limits   = { cpu = "500m", memory = "512Mi" }
      }
    }
    audit = {
      replicas = 1
      resources = {
        requests = { cpu = "100m", memory = "256Mi" }
        limits   = { cpu = "500m", memory = "512Mi" }
      }
    }
    podDisruptionBudget = {
      enabled        = true
      maxUnavailable = 1
    }
  })]

  depends_on = [module.eks]
}

# ── Kubecost ──────────────────────────────────────────────────────────────
resource "helm_release" "kubecost" {
  count      = var.enable_kubecost ? 1 : 0
  name       = "kubecost"
  namespace  = kubernetes_namespace.namespaces["kubecost"].metadata[0].name
  repository = "https://kubecost.github.io/cost-analyzer/"
  chart      = "cost-analyzer"
  version    = "2.3.4"

  values = [yamlencode({
    global = {
      prometheus = {
        enabled = false
        fqdn    = "http://kube-prometheus-stack-prometheus.monitoring.svc.cluster.local:9090"
      }
    }
    persistentVolume = {
      enabled      = true
      size         = "32Gi"
      storageClass = "gp3"
    }
  })]

  depends_on = [module.eks, helm_release.kube_prometheus_stack]
}

# ── Reloader ──────────────────────────────────────────────────────────────
resource "helm_release" "reloader" {
  count      = var.enable_reloader ? 1 : 0
  name       = "reloader"
  namespace  = kubernetes_namespace.namespaces["reloader"].metadata[0].name
  repository = "https://stakater.github.io/stakater-charts"
  chart      = "reloader"
  version    = "1.0.119"

  values = [yamlencode({
    reloader = {
      reloadStrategy = "annotations"
    }
  })]

  depends_on = [module.eks]
}

# ── AWS Node Termination Handler ──────────────────────────────────────────
resource "helm_release" "node_termination_handler" {
  count      = var.enable_node_termination_handler ? 1 : 0
  name       = "aws-node-termination-handler"
  namespace  = "kube-system"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-node-termination-handler"
  version    = "0.21.0"

  values = [yamlencode({
    enableSpotInterruptionDraining = true
    enableScheduledEventDraining   = true
    enableRebalanceDraining        = true
    enableSQSTermination           = true
    queueURL                       = var.enable_karpenter ? aws_sqs_queue.karpenter[0].url : ""
    managedAsgTag                  = "k8s.io/cluster-autoscaler/enabled"
    tolerations = [{ operator = "Exists" }]
  })]

  depends_on = [module.eks]
}

# ── KEDA — Kubernetes Event-Driven Autoscaler ─────────────────────────────
resource "helm_release" "keda" {
  name       = "keda"
  namespace  = kubernetes_namespace.namespaces["keda"].metadata[0].name
  repository = "https://kedacore.github.io/charts"
  chart      = "keda"
  version    = "2.14.2"

  values = [yamlencode({
    operator = {
      replicaCount = 2
      resources = {
        requests = { cpu = "100m", memory = "128Mi" }
        limits   = { cpu = "500m", memory = "512Mi" }
      }
    }
    metricsServer = {
      replicaCount = 2
    }
    prometheus = {
      operator = {
        enabled = var.enable_prometheus_stack
        serviceMonitor = { enabled = var.enable_prometheus_stack }
      }
    }
  })]

  depends_on = [module.eks]
}
