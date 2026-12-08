# ---------------------------------------------------------------------------------------------------------------------
# AWS CodeDeploy Canary Deployment & Blue/Green Traffic Shifting Layer
# Architecture Decisions: ADR-003, ADR-011
# Automated Canary (10% -> 50% -> 100%) with automatic rollback upon SLI error budget breach
# ---------------------------------------------------------------------------------------------------------------------

# 1. Green Target Groups (Standby for Canary & Replacement Tasks)
resource "aws_lb_target_group" "services_green" {
  #checkov:skip=CKV_AWS_378: Target groups communicate over VPC private networks using HTTP to reduce task CPU overhead
  for_each = var.enable_canary_deployment ? var.services_config : {}

  name        = substr("${var.project}-${var.environment}-${replace(var.cluster_name, "_", "-")}-${replace(each.key, "_", "-")}-grn", 0, 32)
  port        = var.container_port
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip"

  deregistration_delay = var.deregistration_delay

  health_check {
    enabled             = true
    path                = "/healthz"
    port                = "traffic-port"
    protocol            = "HTTP"
    interval            = 10
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
    matcher             = "200-299"
  }

  tags = merge(local.common_tags, {
    Name        = "${local.cluster_full_name}-${each.key}-green-tg"
    ServiceRole = each.key
    Deployment  = "canary-green"
  })
}

# 2. ALB Test Listener for CodeDeploy Pre-Traffic Validation
resource "aws_lb_listener" "test" {
  #checkov:skip=CKV_AWS_2: Test listener used internally by CodeDeploy for health validation before shifting traffic
  #checkov:skip=CKV_AWS_103: Test listener used inside VPC
  count             = var.enable_canary_deployment ? 1 : 0
  load_balancer_arn = aws_lb.main.arn
  port              = var.alb_test_listener_port
  protocol          = "HTTP"

  default_action {
    type = "fixed-response"

    fixed_response {
      content_type = "application/json"
      message_body = jsonencode({
        status  = "canary-test-listener"
        message = "Nib-Barrel CodeDeploy Test Listener active"
      })
      status_code = "200"
    }
  }

  tags = merge(local.common_tags, {
    Name = "${local.cluster_full_name}-test-listener"
  })
}

resource "aws_security_group_rule" "alb_test_ingress" {
  count             = var.enable_canary_deployment ? 1 : 0
  type              = "ingress"
  description       = "Allow inbound HTTP test traffic for CodeDeploy canary verification"
  from_port         = var.alb_test_listener_port
  to_port           = var.alb_test_listener_port
  protocol          = "tcp"
  cidr_blocks       = var.alb_ingress_cidr_blocks
  security_group_id = aws_security_group.alb.id
}

# 3. AWS CodeDeploy Application & Custom Canary Deployment Configurations
resource "aws_codedeploy_app" "ecs" {
  count            = var.enable_canary_deployment ? 1 : 0
  compute_platform = "ECS"
  name             = "${local.cluster_full_name}-codedeploy-app"

  tags = merge(local.common_tags, {
    Name = "${local.cluster_full_name}-codedeploy-app"
  })
}

resource "aws_codedeploy_deployment_config" "canary" {
  count                  = var.enable_canary_deployment ? 1 : 0
  deployment_config_name = "${local.cluster_full_name}-canary-10pct-5min"
  compute_platform       = "ECS"

  traffic_routing_config {
    type = "TimeBasedCanary"

    time_based_canary {
      percentage = 10
      interval   = 5
    }
  }
}

# 4. CloudWatch Metric Alarms for SLI Error Budget Breach Rollback
resource "aws_cloudwatch_metric_alarm" "service_sli_5xx" {
  for_each = var.enable_canary_deployment ? var.services_config : {}

  alarm_name          = "${local.cluster_full_name}-${each.key}-sli-error-budget"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "HTTPCode_Target_5XX_Count"
  namespace           = "AWS/ApplicationELB"
  period              = 60
  statistic           = "Sum"
  threshold           = 10
  alarm_description   = "Triggers immediate CodeDeploy Canary rollback if 5XX errors breach SLI budget for ${each.key}"

  dimensions = {
    TargetGroup  = aws_lb_target_group.services[each.key].arn_suffix
    LoadBalancer = aws_lb.main.arn_suffix
  }

  tags = merge(local.common_tags, {
    Name        = "${local.cluster_full_name}-${each.key}-sli-alarm"
    ServiceRole = each.key
  })
}

# 5. IAM Role for AWS CodeDeploy ECS Deployment
resource "aws_iam_role" "codedeploy" {
  count       = var.enable_canary_deployment ? 1 : 0
  name_prefix = substr("${local.cluster_full_name}-cd-", 0, 32)
  description = "IAM role for CodeDeploy to manage ECS Blue/Green and Canary shifts for ${local.cluster_full_name}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "codedeploy.amazonaws.com"
        }
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "codedeploy_ecs" {
  count      = var.enable_canary_deployment ? 1 : 0
  role       = aws_iam_role.codedeploy[0].name
  policy_arn = "arn:aws:iam::aws:policy/AWSCodeDeployRoleForECS"
}

# 6. AWS CodeDeploy Deployment Groups per ECS Service
resource "aws_codedeploy_deployment_group" "services" {
  for_each = var.enable_canary_deployment ? var.services_config : {}

  app_name               = aws_codedeploy_app.ecs[0].name
  deployment_group_name  = "${local.cluster_full_name}-${each.key}-canary-dg"
  service_role_arn       = aws_iam_role.codedeploy[0].arn
  deployment_config_name = var.canary_deployment_config_name != "" ? var.canary_deployment_config_name : aws_codedeploy_deployment_config.canary[0].id

  auto_rollback_configuration {
    enabled = true
    events  = ["DEPLOYMENT_FAILURE", "DEPLOYMENT_STOP_ON_ALARM"]
  }

  blue_green_deployment_config {
    deployment_ready_option {
      action_on_timeout = "CONTINUE_DEPLOYMENT"
    }

    terminate_blue_instances_on_deployment_success {
      action                           = "TERMINATE"
      termination_wait_time_in_minutes = 5
    }
  }

  deployment_style {
    deployment_option = "WITH_TRAFFIC_CONTROL"
    deployment_type   = "BLUE_GREEN"
  }

  ecs_service {
    cluster_name = aws_ecs_cluster.main.name
    service_name = aws_ecs_service.services[each.key].name
  }

  load_balancer_info {
    target_group_pair_info {
      prod_traffic_route {
        listener_arns = [aws_lb_listener.http.arn]
      }

      test_traffic_route {
        listener_arns = [aws_lb_listener.test[0].arn]
      }

      target_group {
        name = aws_lb_target_group.services[each.key].name
      }

      target_group {
        name = aws_lb_target_group.services_green[each.key].name
      }
    }
  }

  alarm_configuration {
    alarms  = [aws_cloudwatch_metric_alarm.service_sli_5xx[each.key].alarm_name]
    enabled = true
  }

  tags = merge(local.common_tags, {
    Name        = "${local.cluster_full_name}-${each.key}-canary-dg"
    ServiceRole = each.key
  })
}
