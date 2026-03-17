##############################################################################
# monitoring.tf
# Author : Ram
# Purpose: CloudWatch Alarms, SNS Topics, Dashboards for EKS cluster health
##############################################################################

# ── SNS Topic for Alerts ───────────────────────────────────────────────────
resource "aws_sns_topic" "eks_alerts" {
  name              = "${local.name_prefix}-eks-alerts"
  kms_master_key_id = aws_kms_key.cloudwatch.arn

  tags = local.common_tags
}

resource "aws_sns_topic_policy" "eks_alerts" {
  arn = aws_sns_topic.eks_alerts.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "AllowCloudWatchAlarms"
      Effect = "Allow"
      Principal = { Service = "cloudwatch.amazonaws.com" }
      Action   = "sns:Publish"
      Resource = aws_sns_topic.eks_alerts.arn
    }]
  })
}

# ── CloudWatch Alarms ──────────────────────────────────────────────────────

# Node CPU utilisation high
resource "aws_cloudwatch_metric_alarm" "node_cpu_high" {
  alarm_name          = "${local.name_prefix}-node-cpu-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "node_cpu_utilization"
  namespace           = "ContainerInsights"
  period              = 60
  statistic           = "Average"
  threshold           = 80
  alarm_description   = "EKS node CPU utilisation is above 80% for 3 consecutive minutes"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.eks_alerts.arn]
  ok_actions          = [aws_sns_topic.eks_alerts.arn]

  dimensions = {
    ClusterName = var.cluster_name
  }

  tags = local.common_tags
}

# Node memory utilisation high
resource "aws_cloudwatch_metric_alarm" "node_memory_high" {
  alarm_name          = "${local.name_prefix}-node-memory-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "node_memory_utilization"
  namespace           = "ContainerInsights"
  period              = 60
  statistic           = "Average"
  threshold           = 80
  alarm_description   = "EKS node memory utilisation is above 80%"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.eks_alerts.arn]
  ok_actions          = [aws_sns_topic.eks_alerts.arn]

  dimensions = {
    ClusterName = var.cluster_name
  }

  tags = local.common_tags
}

# Node disk utilisation high
resource "aws_cloudwatch_metric_alarm" "node_disk_high" {
  alarm_name          = "${local.name_prefix}-node-disk-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "node_filesystem_utilization"
  namespace           = "ContainerInsights"
  period              = 300
  statistic           = "Average"
  threshold           = 85
  alarm_description   = "EKS node disk utilisation above 85%"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.eks_alerts.arn]

  dimensions = {
    ClusterName = var.cluster_name
  }

  tags = local.common_tags
}

# Number of failed nodes
resource "aws_cloudwatch_metric_alarm" "failed_node_count" {
  alarm_name          = "${local.name_prefix}-failed-nodes"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "cluster_failed_node_count"
  namespace           = "ContainerInsights"
  period              = 60
  statistic           = "Maximum"
  threshold           = 0
  alarm_description   = "One or more EKS nodes have entered a failed state"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.eks_alerts.arn]
  ok_actions          = [aws_sns_topic.eks_alerts.arn]

  dimensions = {
    ClusterName = var.cluster_name
  }

  tags = local.common_tags
}

# Pod count exceeds threshold (potential resource pressure)
resource "aws_cloudwatch_metric_alarm" "pod_count_high" {
  alarm_name          = "${local.name_prefix}-pod-count-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "pod_number_of_running_pods"
  namespace           = "ContainerInsights"
  period              = 60
  statistic           = "Maximum"
  threshold           = 450
  alarm_description   = "Running pod count exceeds safe threshold (450/500 max)"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.eks_alerts.arn]

  dimensions = {
    ClusterName = var.cluster_name
  }

  tags = local.common_tags
}

# ── CloudWatch Log Metric Filters — from EKS Control Plane logs ───────────

resource "aws_cloudwatch_log_metric_filter" "api_5xx_errors" {
  name           = "${local.name_prefix}-api-5xx-errors"
  log_group_name = "/aws/eks/${var.cluster_name}/cluster"
  pattern        = "[timestamp, request_id, event_type=\"ResponseComplete\", verb, resource, namespace, name, statusCode=\"5*\"]"

  metric_transformation {
    name          = "ApiServer5xxErrors"
    namespace     = "${var.cluster_name}/EKS"
    value         = "1"
    default_value = "0"
  }

  depends_on = [module.eks]
}

resource "aws_cloudwatch_metric_alarm" "api_5xx_errors" {
  alarm_name          = "${local.name_prefix}-api-5xx-errors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "ApiServer5xxErrors"
  namespace           = "${var.cluster_name}/EKS"
  period              = 60
  statistic           = "Sum"
  threshold           = 10
  alarm_description   = "EKS API server returned 5xx errors — investigate immediately"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.eks_alerts.arn]
  ok_actions          = [aws_sns_topic.eks_alerts.arn]

  tags = local.common_tags
}

resource "aws_cloudwatch_log_metric_filter" "unauthorized_api_calls" {
  name           = "${local.name_prefix}-unauthorized-api-calls"
  log_group_name = "/aws/eks/${var.cluster_name}/cluster"
  pattern        = "{ ($.verb = \"*\") && ($.responseStatus.code = 401 || $.responseStatus.code = 403) }"

  metric_transformation {
    name          = "UnauthorizedApiCalls"
    namespace     = "${var.cluster_name}/EKS"
    value         = "1"
    default_value = "0"
  }

  depends_on = [module.eks]
}

resource "aws_cloudwatch_metric_alarm" "unauthorized_api_calls" {
  alarm_name          = "${local.name_prefix}-unauthorized-api-calls"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "UnauthorizedApiCalls"
  namespace           = "${var.cluster_name}/EKS"
  period              = 300
  statistic           = "Sum"
  threshold           = 5
  alarm_description   = "Potential security incident — repeated unauthorized API calls to EKS"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.eks_alerts.arn]

  tags = local.common_tags
}

# ── CloudWatch Dashboard ──────────────────────────────────────────────────
resource "aws_cloudwatch_dashboard" "eks" {
  dashboard_name = "${local.name_prefix}-eks-overview"

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6
        properties = {
          title  = "Node CPU Utilisation (%)"
          region = var.aws_region
          metrics = [
            ["ContainerInsights", "node_cpu_utilization", "ClusterName", var.cluster_name]
          ]
          period = 60
          stat   = "Average"
          view   = "timeSeries"
          yAxis  = { left = { min = 0, max = 100 } }
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 0
        width  = 12
        height = 6
        properties = {
          title  = "Node Memory Utilisation (%)"
          region = var.aws_region
          metrics = [
            ["ContainerInsights", "node_memory_utilization", "ClusterName", var.cluster_name]
          ]
          period = 60
          stat   = "Average"
          view   = "timeSeries"
          yAxis  = { left = { min = 0, max = 100 } }
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 8
        height = 6
        properties = {
          title  = "Running Pods"
          region = var.aws_region
          metrics = [
            ["ContainerInsights", "pod_number_of_running_pods", "ClusterName", var.cluster_name]
          ]
          period = 60
          stat   = "Maximum"
          view   = "timeSeries"
        }
      },
      {
        type   = "metric"
        x      = 8
        y      = 6
        width  = 8
        height = 6
        properties = {
          title  = "Failed Nodes"
          region = var.aws_region
          metrics = [
            ["ContainerInsights", "cluster_failed_node_count", "ClusterName", var.cluster_name]
          ]
          period = 60
          stat   = "Maximum"
          view   = "timeSeries"
        }
      },
      {
        type   = "metric"
        x      = 16
        y      = 6
        width  = 8
        height = 6
        properties = {
          title  = "API Server 5xx Errors"
          region = var.aws_region
          metrics = [
            ["${var.cluster_name}/EKS", "ApiServer5xxErrors"]
          ]
          period = 60
          stat   = "Sum"
          view   = "timeSeries"
        }
      },
      {
        type   = "alarm"
        x      = 0
        y      = 12
        width  = 24
        height = 4
        properties = {
          title = "EKS Cluster Alarms"
          alarms = [
            aws_cloudwatch_metric_alarm.node_cpu_high.arn,
            aws_cloudwatch_metric_alarm.node_memory_high.arn,
            aws_cloudwatch_metric_alarm.node_disk_high.arn,
            aws_cloudwatch_metric_alarm.failed_node_count.arn,
            aws_cloudwatch_metric_alarm.pod_count_high.arn,
            aws_cloudwatch_metric_alarm.api_5xx_errors.arn,
            aws_cloudwatch_metric_alarm.unauthorized_api_calls.arn,
          ]
        }
      }
    ]
  })
}
