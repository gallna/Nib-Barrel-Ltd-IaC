terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

# 1. Amazon Managed Prometheus (AMP) Workspace
resource "aws_prometheus_workspace" "main" {
  alias = "gm-${var.environment}-amp"

  tags = {
    Name               = "gm-${var.environment}-amp"
    Environment        = var.environment
    ServiceDomain      = "platform"
    ServicePath        = "shared"
    OwnerSquad         = "observability-sre"
    DataClassification = "internal"
    BackupTier         = "standard"
    ManagedBy          = "opentofu"
    StateLayer         = "03-compute-apps"
  }
}

# 2. Amazon Managed Grafana (AMG) Workspace
resource "aws_grafana_workspace" "main" {
  name                     = "gm-${var.environment}-grafana"
  account_access_type      = "CURRENT_ACCOUNT"
  authentication_providers = ["AWS_SSO"]
  permission_type          = "SERVICE_MANAGED"
  data_sources             = ["PROMETHEUS", "CLOUDWATCH", "XRAY"]

  tags = {
    Name               = "gm-${var.environment}-grafana"
    Environment        = var.environment
    ServiceDomain      = "platform"
    ServicePath        = "shared"
    OwnerSquad         = "observability-sre"
    DataClassification = "internal"
    BackupTier         = "standard"
    ManagedBy          = "opentofu"
    StateLayer         = "03-compute-apps"
  }
}

# 3. Basic Alerting Channels (SNS)
resource "aws_sns_topic" "alerts" {
  name              = "gm-${var.environment}-alerts"
  kms_master_key_id = "alias/aws/sns"

  tags = {
    Name               = "gm-${var.environment}-alerts"
    Environment        = var.environment
    ServiceDomain      = "platform"
    ServicePath        = "shared"
    OwnerSquad         = "observability-sre"
    DataClassification = "internal"
    BackupTier         = "standard"
    ManagedBy          = "opentofu"
    StateLayer         = "03-compute-apps"
  }
}

resource "aws_sns_topic_policy" "default" {
  arn    = aws_sns_topic.alerts.arn
  policy = data.aws_iam_policy_document.sns_topic_policy.json
}

data "aws_iam_policy_document" "sns_topic_policy" {
  statement {
    actions = ["sns:Publish"]
    effect  = "Allow"
    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com"]
    }
    resources = [aws_sns_topic.alerts.arn]
  }
}

# X-Ray Sampling
resource "aws_xray_sampling_rule" "errors" {
  rule_name      = "gm-${var.environment}-errors-slo-breach"
  priority       = 10
  version        = 1
  reservoir_size = 100
  fixed_rate     = 1.0 # 100%
  url_path       = "*"
  host           = "*"
  http_method    = "*"
  service_type   = "*"
  service_name   = "*"
  resource_arn   = "*"
  attributes = {
    Error = "true"
  }
}

resource "aws_xray_sampling_rule" "baseline" {
  rule_name      = "gm-${var.environment}-baseline"
  priority       = 1000
  version        = 1
  reservoir_size = 1
  fixed_rate     = 0.005 # 0.5%
  url_path       = "*"
  host           = "*"
  http_method    = "*"
  service_type   = "*"
  service_name   = "*"
  resource_arn   = "*"
}

# SLO Burn Rate Alerting (SEV-1 example)
resource "aws_cloudwatch_metric_alarm" "slo_burn_sev1" {
  alarm_name          = "gm-${var.environment}-slo-burn-sev1"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "BurnRate"
  namespace           = "SLO"
  period              = 300 # 5 min short window
  statistic           = "Average"
  threshold           = 14.4
  alarm_description   = "SEV-1: Burn rate > 14.4x for 5m. 2% error budget exhausted in 1h."
  alarm_actions       = [aws_sns_topic.alerts.arn, var.pagerduty_sns_topic_arn != "" ? var.pagerduty_sns_topic_arn : aws_sns_topic.alerts.arn]

  dimensions = {
    Environment = var.environment
    Service     = "payments"
  }
}

# Synthetics
resource "aws_iam_role" "canary_role" {
  name = "gm-${var.environment}-canary-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_synthetics_canary" "api_test" {
  name                 = "gm-${var.environment}-api-test"
  artifact_s3_location = "s3://gm-${var.environment}-canary-artifacts-${data.aws_caller_identity.current.account_id}/"
  execution_role_arn   = aws_iam_role.canary_role.arn
  handler              = "exports.handler"
  zip_file             = "${path.module}/canary_dummy.zip"
  runtime_version      = "syn-nodejs-puppeteer-3.8"

  schedule {
    expression = "rate(1 minute)"
  }

  tags = {
    is_synthetic = "true"
  }
}

data "aws_caller_identity" "current" {}

resource "aws_s3_bucket" "canary_artifacts" {
  bucket = "gm-${var.environment}-canary-artifacts-${data.aws_caller_identity.current.account_id}"
}

# FIS Chaos Experiments
resource "aws_iam_role" "fis_role" {
  count = var.enable_chaos_experiments ? 1 : 0
  name  = "gm-${var.environment}-fis-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "fis.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_fis_experiment_template" "az_blackhole" {
  count       = var.enable_chaos_experiments ? 1 : 0
  description = "Simulate AZ failure"
  role_arn    = aws_iam_role.fis_role[0].arn

  stop_condition {
    source = "none"
  }

  action {
    name      = "az-blackhole"
    action_id = "aws:network:inject-api-internal-error"
    target {
      key   = "Subnets"
      value = "target-subnets"
    }
  }

  target {
    name           = "target-subnets"
    resource_type  = "aws:ec2:subnet"
    selection_mode = "ALL"
    resource_tag {
      key   = "Environment"
      value = var.environment
    }
  }

  tags = {
    Name = "gm-${var.environment}-fis-az-blackhole"
  }
}
