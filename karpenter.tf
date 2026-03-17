##############################################################################
# karpenter.tf
# Author : Ram
# Purpose: Karpenter — intelligent node provisioning with NodePools,
#          EC2NodeClass, spot + on-demand provisioning
##############################################################################

# ── SQS Queue for Spot Interruption Handling ──────────────────────────────
resource "aws_sqs_queue" "karpenter" {
  count                     = var.enable_karpenter ? 1 : 0
  name                      = "${local.name_prefix}-karpenter"
  message_retention_seconds = 300
  sqs_managed_sse_enabled   = true

  tags = local.common_tags
}

resource "aws_sqs_queue_policy" "karpenter" {
  count     = var.enable_karpenter ? 1 : 0
  queue_url = aws_sqs_queue.karpenter[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "EC2InterruptionPolicy"
        Effect = "Allow"
        Principal = {
          Service = [
            "events.amazonaws.com",
            "sqs.amazonaws.com"
          ]
        }
        Action   = "sqs:SendMessage"
        Resource = aws_sqs_queue.karpenter[0].arn
      }
    ]
  })
}

# ── EventBridge Rules — Spot + Instance events → SQS ─────────────────────
resource "aws_cloudwatch_event_rule" "spot_interruption" {
  count       = var.enable_karpenter ? 1 : 0
  name        = "${local.name_prefix}-spot-interruption"
  description = "Capture EC2 Spot Instance Interruption Warnings"

  event_pattern = jsonencode({
    source      = ["aws.ec2"]
    detail-type = ["EC2 Spot Instance Interruption Warning"]
  })

  tags = local.common_tags
}

resource "aws_cloudwatch_event_target" "spot_interruption" {
  count     = var.enable_karpenter ? 1 : 0
  rule      = aws_cloudwatch_event_rule.spot_interruption[0].name
  target_id = "karpenter-sqs"
  arn       = aws_sqs_queue.karpenter[0].arn
}

resource "aws_cloudwatch_event_rule" "instance_state_change" {
  count       = var.enable_karpenter ? 1 : 0
  name        = "${local.name_prefix}-instance-state"
  description = "Capture EC2 Instance State Change Notifications"

  event_pattern = jsonencode({
    source      = ["aws.ec2"]
    detail-type = ["EC2 Instance State-change Notification"]
  })

  tags = local.common_tags
}

resource "aws_cloudwatch_event_target" "instance_state_change" {
  count     = var.enable_karpenter ? 1 : 0
  rule      = aws_cloudwatch_event_rule.instance_state_change[0].name
  target_id = "karpenter-sqs"
  arn       = aws_sqs_queue.karpenter[0].arn
}

resource "aws_cloudwatch_event_rule" "scheduled_change" {
  count       = var.enable_karpenter ? 1 : 0
  name        = "${local.name_prefix}-scheduled-change"
  description = "Capture AWS Health Scheduled Change Events"

  event_pattern = jsonencode({
    source      = ["aws.health"]
    detail-type = ["AWS Health Event"]
  })

  tags = local.common_tags
}

resource "aws_cloudwatch_event_target" "scheduled_change" {
  count     = var.enable_karpenter ? 1 : 0
  rule      = aws_cloudwatch_event_rule.scheduled_change[0].name
  target_id = "karpenter-sqs"
  arn       = aws_sqs_queue.karpenter[0].arn
}

# ── Karpenter Helm Release ────────────────────────────────────────────────
resource "helm_release" "karpenter" {
  count            = var.enable_karpenter ? 1 : 0
  namespace        = "kube-system"
  name             = "karpenter"
  repository       = "oci://public.ecr.aws/karpenter"
  chart            = "karpenter"
  version          = var.karpenter_version
  create_namespace = false

  values = [yamlencode({
    serviceAccount = {
      annotations = {
        "eks.amazonaws.com/role-arn" = module.irsa_karpenter.iam_role_arn
      }
    }
    settings = {
      clusterName       = var.cluster_name
      clusterEndpoint   = module.eks.cluster_endpoint
      interruptionQueue = aws_sqs_queue.karpenter[0].name
    }
    controller = {
      resources = {
        requests = { cpu = "250m", memory = "512Mi" }
        limits   = { cpu = "1", memory = "1Gi" }
      }
    }
    replicas = 2
    topologySpreadConstraints = [{
      maxSkew           = 1
      topologyKey       = "topology.kubernetes.io/zone"
      whenUnsatisfiable = "DoNotSchedule"
    }]
    podDisruptionBudget = {
      maxUnavailable = 1
    }
    tolerations = [{
      key      = "CriticalAddonsOnly"
      operator = "Exists"
    }]
  })]

  depends_on = [module.eks, module.irsa_karpenter]
}

# ── Karpenter EC2NodeClass ────────────────────────────────────────────────
resource "kubectl_manifest" "karpenter_node_class_default" {
  count = var.enable_karpenter ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "karpenter.k8s.aws/v1beta1"
    kind       = "EC2NodeClass"
    metadata = {
      name = "default"
    }
    spec = {
      amiFamily = "AL2"
      role      = split("/", local.node_iam_role_arn)[1]

      subnetSelectorTerms = [{
        tags = { "karpenter.sh/discovery" = var.cluster_name }
      }]

      securityGroupSelectorTerms = [{
        tags = { "karpenter.sh/discovery" = var.cluster_name }
      }]

      blockDeviceMappings = [{
        deviceName = "/dev/xvda"
        ebs = {
          volumeSize          = "100Gi"
          volumeType          = "gp3"
          iops                = 3000
          throughput          = 125
          encrypted           = true
          deleteOnTermination = true
        }
      }]

      metadataOptions = {
        httpEndpoint            = "enabled"
        httpProtocolIPv6        = "disabled"
        httpPutResponseHopLimit = 2
        httpTokens              = "required"
      }

      tags = local.common_tags
    }
  })

  depends_on = [helm_release.karpenter]
}

# ── Karpenter NodePool — General Purpose ─────────────────────────────────
resource "kubectl_manifest" "karpenter_node_pool_general" {
  count = var.enable_karpenter ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "karpenter.sh/v1beta1"
    kind       = "NodePool"
    metadata = {
      name = "general"
    }
    spec = {
      template = {
        metadata = {
          labels = {
            "provisioner" = "karpenter"
            "node-pool"   = "general"
          }
        }
        spec = {
          nodeClassRef = {
            apiVersion = "karpenter.k8s.aws/v1beta1"
            kind       = "EC2NodeClass"
            name       = "default"
          }
          requirements = [
            { key = "karpenter.k8s.aws/instance-category", operator = "In",    values = ["m", "c", "r"] },
            { key = "karpenter.k8s.aws/instance-generation", operator = "Gt",  values = ["4"] },
            { key = "karpenter.sh/capacity-type",            operator = "In",  values = ["spot", "on-demand"] },
            { key = "kubernetes.io/arch",                    operator = "In",  values = ["amd64"] },
            { key = "topology.kubernetes.io/zone",           operator = "In",  values = local.azs },
          ]
          expireAfter = "720h"
        }
      }
      limits = {
        cpu    = "1000"
        memory = "4000Gi"
      }
      disruption = {
        consolidationPolicy = "WhenUnderutilized"
        consolidateAfter    = "30s"
      }
    }
  })

  depends_on = [kubectl_manifest.karpenter_node_class_default]
}

# ── Karpenter NodePool — Spot Only ────────────────────────────────────────
resource "kubectl_manifest" "karpenter_node_pool_spot" {
  count = var.enable_karpenter ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "karpenter.sh/v1beta1"
    kind       = "NodePool"
    metadata = {
      name = "spot"
    }
    spec = {
      template = {
        metadata = {
          labels = {
            "provisioner" = "karpenter"
            "node-pool"   = "spot"
          }
        }
        spec = {
          nodeClassRef = {
            apiVersion = "karpenter.k8s.aws/v1beta1"
            kind       = "EC2NodeClass"
            name       = "default"
          }
          requirements = [
            { key = "karpenter.sh/capacity-type",  operator = "In", values = ["spot"] },
            { key = "kubernetes.io/arch",           operator = "In", values = ["amd64"] },
            { key = "karpenter.k8s.aws/instance-category", operator = "In", values = ["m", "c"] },
          ]
          taints = [{
            key    = "spot"
            value  = "true"
            effect = "NoSchedule"
          }]
          expireAfter = "168h"
        }
      }
      limits = {
        cpu    = "500"
        memory = "2000Gi"
      }
      disruption = {
        consolidationPolicy = "WhenUnderutilized"
        consolidateAfter    = "30s"
      }
    }
  })

  depends_on = [kubectl_manifest.karpenter_node_class_default]
}
