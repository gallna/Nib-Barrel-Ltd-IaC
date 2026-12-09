# ---------------------------------------------------------------------------------------------------------------------
# Reusable ECS on AWS Fargate (ARM64 / Graviton) Compute Module
# Architecture Decisions: ADR-003, ADR-005, ADR-010
# Compliant with Module Contracts (docs/lld/module-contracts.md)
# ---------------------------------------------------------------------------------------------------------------------

data "aws_region" "current" {}

locals {
  cluster_full_name = "${var.project}-${var.environment}-${replace(var.cluster_name, "_", "-")}"
  alb_name          = substr("${var.project}-${var.environment}-${replace(var.cluster_name, "_", "-")}-alb", 0, 32)

  common_tags = {
    Environment        = var.environment
    ServiceDomain      = var.service_domain
    ServicePath        = var.service_path
    OwnerSquad         = var.owner_squad
    DataClassification = var.data_classification
    BackupTier         = var.backup_tier
    ManagedBy          = "opentofu"
    StateLayer         = "03-compute-apps"
  }

  otel_config_amp = <<-YAML
    receivers:
      otlp:
        protocols:
          grpc:
            endpoint: 0.0.0.0:4317
          http:
            endpoint: 0.0.0.0:4318
      awsxray:
        endpoint: 0.0.0.0:2000
        transport: udp
    processors:
      batch:
        timeout: 1s
        send_batch_size: 1024
    extensions:
      sigv4auth:
        region: ${data.aws_region.current.region}
        service: aps
    exporters:
      awsxray:
        region: ${data.aws_region.current.region}
      prometheusremotewrite:
        endpoint: ${var.amp_remote_write_endpoint}
        auth:
          authenticator: sigv4auth
      logging:
        verbosity: basic
    service:
      extensions: [sigv4auth]
      pipelines:
        traces:
          receivers: [otlp, awsxray]
          processors: [batch]
          exporters: [awsxray]
        metrics:
          receivers: [otlp]
          processors: [batch]
          exporters: [prometheusremotewrite, logging]
  YAML

  otel_config_basic = <<-YAML
    receivers:
      otlp:
        protocols:
          grpc:
            endpoint: 0.0.0.0:4317
          http:
            endpoint: 0.0.0.0:4318
      awsxray:
        endpoint: 0.0.0.0:2000
        transport: udp
    processors:
      batch:
        timeout: 1s
        send_batch_size: 1024
    exporters:
      awsxray:
        region: ${data.aws_region.current.region}
      logging:
        verbosity: basic
    service:
      pipelines:
        traces:
          receivers: [otlp, awsxray]
          processors: [batch]
          exporters: [awsxray, logging]
        metrics:
          receivers: [otlp]
          processors: [batch]
          exporters: [logging]
  YAML

  otel_collector_config = var.amp_remote_write_endpoint != "" ? local.otel_config_amp : local.otel_config_basic
}

# ---------------------------------------------------------------------------------------------------------------------
# 1. Amazon ECS Cluster
# ---------------------------------------------------------------------------------------------------------------------

resource "aws_ecs_cluster" "main" {
  name = local.cluster_full_name

  setting {
    name  = "containerInsights"
    value = "enhanced"
  }

  tags = merge(local.common_tags, {
    Name = local.cluster_full_name
  })
}

resource "aws_ecs_cluster_capacity_providers" "main" {
  cluster_name = aws_ecs_cluster.main.name

  capacity_providers = ["FARGATE", "FARGATE_SPOT"]

  default_capacity_provider_strategy {
    capacity_provider = "FARGATE"
    weight            = 100
    base              = 1
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# 2. Security Groups (ALB & ECS Tasks)
# ---------------------------------------------------------------------------------------------------------------------

resource "aws_security_group" "alb" {
  #checkov:skip=CKV_AWS_260: ALB requires public ingress on port 80/443 for API traffic
  name_prefix = substr("${local.cluster_full_name}-alb-sg-", 0, 32)
  description = "Security group for ${local.cluster_full_name} Application Load Balancer"
  vpc_id      = var.vpc_id

  tags = merge(local.common_tags, {
    Name = "${local.cluster_full_name}-alb-sg"
  })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group_rule" "alb_http_ingress" {
  #checkov:skip=CKV_AWS_260: ALB requires ingress on port 80 for edge routing and AGA backend
  type              = "ingress"
  description       = "Allow inbound HTTP from permitted CIDRs"
  from_port         = 80
  to_port           = 80
  protocol          = "tcp"
  cidr_blocks       = var.alb_ingress_cidr_blocks
  security_group_id = aws_security_group.alb.id
}

resource "aws_security_group_rule" "alb_https_ingress" {
  type              = "ingress"
  description       = "Allow inbound HTTPS from permitted CIDRs"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = var.alb_ingress_cidr_blocks
  security_group_id = aws_security_group.alb.id
}

resource "aws_security_group_rule" "alb_to_tasks_egress" {
  type                     = "egress"
  description              = "Allow traffic from ALB to ECS Fargate tasks on container port"
  from_port                = var.container_port
  to_port                  = var.container_port
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.ecs_tasks.id
  security_group_id        = aws_security_group.alb.id
}

resource "aws_security_group" "ecs_tasks" {
  name_prefix = substr("${local.cluster_full_name}-tasks-sg-", 0, 32)
  description = "Security group for ${local.cluster_full_name} ECS Fargate tasks"
  vpc_id      = var.vpc_id

  tags = merge(local.common_tags, {
    Name = "${local.cluster_full_name}-tasks-sg"
  })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group_rule" "tasks_from_alb_ingress" {
  type                     = "ingress"
  description              = "Allow inbound traffic from ALB on container port"
  from_port                = var.container_port
  to_port                  = var.container_port
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.alb.id
  security_group_id        = aws_security_group.ecs_tasks.id
}

resource "aws_security_group_rule" "tasks_https_egress" {
  #checkov:skip=CKV_AWS_382: Outbound HTTPS to 0.0.0.0/0 required for AWS APIs, ECR, SQS, CloudWatch
  type              = "egress"
  description       = "Allow outbound HTTPS traffic for AWS APIs, PrivateLink, ECR, SQS, CloudWatch"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.ecs_tasks.id
}

resource "aws_security_group_rule" "tasks_db_postgres_egress" {
  type              = "egress"
  description       = "Allow outbound traffic to Aurora PostgreSQL / RDS Proxy within VPC"
  from_port         = 5432
  to_port           = 5432
  protocol          = "tcp"
  cidr_blocks       = ["10.0.0.0/8"]
  security_group_id = aws_security_group.ecs_tasks.id
}

resource "aws_security_group_rule" "tasks_db_mysql_egress" {
  type              = "egress"
  description       = "Allow outbound traffic to Aurora MySQL / RDS Proxy within VPC"
  from_port         = 3306
  to_port           = 3306
  protocol          = "tcp"
  cidr_blocks       = ["10.0.0.0/8"]
  security_group_id = aws_security_group.ecs_tasks.id
}

resource "aws_security_group_rule" "tasks_valkey_egress" {
  type              = "egress"
  description       = "Allow outbound traffic to ElastiCache Valkey within VPC"
  from_port         = 6379
  to_port           = 6379
  protocol          = "tcp"
  cidr_blocks       = ["10.0.0.0/8"]
  security_group_id = aws_security_group.ecs_tasks.id
}

# ---------------------------------------------------------------------------------------------------------------------
# 3. Application Load Balancer (ALB)
# ---------------------------------------------------------------------------------------------------------------------

resource "aws_lb" "main" {
  #checkov:skip=CKV_AWS_91: ALB access logging managed at edge routing / central S3 in production
  #checkov:skip=CKV_AWS_150: Deletion protection disabled for performance optimization environment
  #checkov:skip=CKV_AWS_2: Plain HTTP listener supported in conjunction with Global Accelerator and WAF
  #checkov:skip=CKV2_AWS_20: TLS 1.3 is terminated at AWS Global Accelerator Anycast edge per ADR-001
  #checkov:skip=CKV2_AWS_76: WAF Log4j rules are attached via regional web acl association
  name                       = local.alb_name
  internal                   = false
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb.id]
  subnets                    = var.public_subnet_ids
  drop_invalid_header_fields = var.alb_drop_invalid_header_fields

  tags = merge(local.common_tags, {
    Name = local.alb_name
  })
}

resource "aws_lb_listener" "http" {
  #checkov:skip=CKV_AWS_2: HTTP listener used as origin target for Global Accelerator and internal testing
  #checkov:skip=CKV_AWS_103: TLS 1.3 is terminated at AWS Global Accelerator Anycast edge per ADR-001
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "fixed-response"

    fixed_response {
      content_type = "application/json"
      message_body = jsonencode({
        status  = 404
        message = "Nib-Barrel Gaming Gateway: Path not matched to active service"
      })
      status_code = "404"
    }
  }

  tags = local.common_tags
}

resource "aws_wafv2_web_acl_association" "alb" {
  count        = var.waf_web_acl_arn != "" ? 1 : 0
  resource_arn = aws_lb.main.arn
  web_acl_arn  = var.waf_web_acl_arn
}

# ---------------------------------------------------------------------------------------------------------------------
# 4. ALB Target Groups & Listener Rules (Path-Based Routing per ADR-003)
# ---------------------------------------------------------------------------------------------------------------------

resource "aws_lb_target_group" "services" {
  #checkov:skip=CKV_AWS_378: Target groups communicate over VPC private networks using HTTP to reduce task CPU overhead
  for_each = var.services_config

  name        = substr("${var.project}-${var.environment}-${replace(var.cluster_name, "_", "-")}-${replace(each.key, "_", "-")}-tg", 0, 32)
  port        = var.container_port
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip"

  # Deregistration delay per sizing model (fast recycling without holding connections)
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
    Name        = "${local.cluster_full_name}-${each.key}-tg"
    ServiceRole = each.key
  })
}

resource "aws_lb_listener_rule" "services" {
  for_each = var.services_config

  listener_arn = aws_lb_listener.http.arn
  priority     = 100 + index(keys(var.services_config), each.key) * 10

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.services[each.key].arn
  }

  condition {
    path_pattern {
      values = [each.value.path]
    }
  }

  tags = merge(local.common_tags, {
    Name        = "${local.cluster_full_name}-${each.key}-rule"
    ServiceRole = each.key
  })
}

# ---------------------------------------------------------------------------------------------------------------------
# 5. IAM Roles for ECS Tasks (Task Execution & Task Role)
# ---------------------------------------------------------------------------------------------------------------------

resource "aws_iam_role" "execution_role" {
  name_prefix = substr("${local.cluster_full_name}-exec-role-", 0, 32)
  description = "ECS Task Execution Role for ${local.cluster_full_name}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "execution_role_standard" {
  role       = aws_iam_role.execution_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "execution_role_kms_secrets" {
  #checkov:skip=CKV_AWS_355: Wildcard resource required for dynamic secrets / KMS access across environments
  #checkov:skip=CKV_AWS_288: Permissions scoped to Secrets Manager and KMS decrypt
  #checkov:skip=CKV_AWS_290: Constrained actions for task execution bootstrap
  name_prefix = "kms-secrets-access-"
  role        = aws_iam_role.execution_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowSecretsManagerAndKMS"
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_role" "task_role" {
  name_prefix = substr("${local.cluster_full_name}-task-role-", 0, 32)
  description = "ECS Task Role for ${local.cluster_full_name} applications and sidecars"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy" "task_role_policy" {
  #checkov:skip=CKV_AWS_355: Wildcard resource required for dynamic SQS queues and X-Ray / Prometheus telemetry
  #checkov:skip=CKV_AWS_288: Permissions constrained to SQS, X-Ray, APS, and CloudWatch metrics
  #checkov:skip=CKV_AWS_290: Write actions scoped to application queues and metrics
  name_prefix = "app-permissions-"
  role        = aws_iam_role.task_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowSQSOperations"
        Effect = "Allow"
        Action = [
          "sqs:SendMessage",
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
          "sqs:GetQueueUrl"
        ]
        Resource = "*"
      },
      {
        Sid    = "AllowXRayTelemetry"
        Effect = "Allow"
        Action = [
          "xray:PutTraceSegments",
          "xray:PutTelemetryRecords",
          "xray:GetSamplingRules",
          "xray:GetSamplingTargets"
        ]
        Resource = "*"
      },
      {
        Sid    = "AllowPrometheusRemoteWrite"
        Effect = "Allow"
        Action = [
          "aps:RemoteWrite",
          "aps:GetSeries",
          "aps:GetLabels"
        ]
        Resource = "*"
      },
      {
        Sid    = "AllowCloudWatchMetrics"
        Effect = "Allow"
        Action = [
          "cloudwatch:PutMetricData"
        ]
        Resource = "*"
      },
      {
        Sid    = "AllowSecretsManagerRead"
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue"
        ]
        Resource = "*"
      },
      {
        Sid    = "AllowAppConfigAccess"
        Effect = "Allow"
        Action = [
          "appconfig:StartConfigurationSession",
          "appconfig:GetLatestConfiguration",
          "appconfig:GetConfiguration"
        ]
        Resource = "*"
      },
      {
        Sid    = "AllowKMSCryptographicOperations"
        Effect = "Allow"
        Action = [
          "kms:GetPublicKey",
          "kms:Sign",
          "kms:Verify",
          "kms:Decrypt",
          "kms:GenerateDataKey",
          "kms:DescribeKey"
        ]
        Resource = "*"
      },
      {
        Sid    = "AllowDynamoDBAuthSessionAccess"
        Effect = "Allow"
        Action = [
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:UpdateItem",
          "dynamodb:DeleteItem",
          "dynamodb:Query",
          "dynamodb:Scan",
          "dynamodb:BatchGetItem",
          "dynamodb:BatchWriteItem"
        ]
        Resource = "*"
      },
      {
        Sid    = "AllowFirehoseStreaming"
        Effect = "Allow"
        Action = [
          "firehose:PutRecord",
          "firehose:PutRecordBatch"
        ]
        Resource = "*"
      }
    ]
  })
}

# ---------------------------------------------------------------------------------------------------------------------
# 6. CloudWatch Log Groups
# ---------------------------------------------------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "services" {
  #checkov:skip=CKV_AWS_158: CloudWatch Log Group uses AWS managed encryption key
  #checkov:skip=CKV_AWS_338: 14 days retention is sufficient for performance optimization / testing environment
  for_each          = var.services_config
  name              = "/ecs/${local.cluster_full_name}/${each.key}"
  retention_in_days = 14

  tags = merge(local.common_tags, {
    Name        = "/ecs/${local.cluster_full_name}/${each.key}"
    ServiceRole = each.key
  })
}

resource "aws_cloudwatch_log_group" "adot" {
  #checkov:skip=CKV_AWS_158: CloudWatch Log Group uses AWS managed encryption key
  #checkov:skip=CKV_AWS_338: 7 days retention is sufficient for ADOT telemetry sidecar logs
  name              = "/ecs/${local.cluster_full_name}/adot"
  retention_in_days = 7

  tags = merge(local.common_tags, {
    Name = "/ecs/${local.cluster_full_name}/adot"
  })
}

resource "aws_cloudwatch_log_group" "workers" {
  #checkov:skip=CKV_AWS_158: CloudWatch Log Group uses AWS managed encryption key
  #checkov:skip=CKV_AWS_338: 14 days retention is sufficient for performance optimization / testing environment
  for_each          = var.workers_config
  name              = "/ecs/${local.cluster_full_name}/worker-${each.key}"
  retention_in_days = 14

  tags = merge(local.common_tags, {
    Name        = "/ecs/${local.cluster_full_name}/worker-${each.key}"
    ServiceRole = "worker-${each.key}"
  })
}

# ---------------------------------------------------------------------------------------------------------------------
# 7. ECS Task Definitions & Services (Fargate ARM64 Graviton per ADR-003)
# ---------------------------------------------------------------------------------------------------------------------

resource "aws_ecs_task_definition" "services" {
  for_each = var.services_config

  family                   = "${local.cluster_full_name}-${each.key}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = tostring(each.value.cpu)
  memory                   = tostring(each.value.memory)
  execution_role_arn       = aws_iam_role.execution_role.arn
  task_role_arn            = aws_iam_role.task_role.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"
  }

  container_definitions = jsonencode([
    # Primary Application Container
    {
      name      = "app"
      image     = var.container_image_uri
      essential = true
      cpu       = each.value.cpu - 256
      memory    = each.value.memory - 512

      portMappings = [
        {
          containerPort = var.container_port
          hostPort      = var.container_port
          protocol      = "tcp"
        }
      ]

      environment = [
        for k, v in merge(var.environment_variables, {
          SERVICE_ROLE                 = each.key
          SERVICE_PATH                 = each.value.path
          CLUSTER_NAME                 = var.cluster_name
          ENVIRONMENT                  = var.environment
          AWS_REGION                   = data.aws_region.current.region
          PORT                         = tostring(var.container_port)
          OTEL_EXPORTER_OTLP_ENDPOINT  = "http://127.0.0.1:4317"
          OTEL_SERVICE_NAME            = "${local.cluster_full_name}-${each.key}"
          APPCONFIG_APPLICATION_ID     = var.enable_appconfig ? aws_appconfig_application.liveops[0].id : ""
          APPCONFIG_ENVIRONMENT_ID     = var.enable_appconfig ? aws_appconfig_environment.liveops[0].environment_id : ""
          APPCONFIG_PROFILE_ID         = var.enable_appconfig ? aws_appconfig_configuration_profile.runtime_config[0].configuration_profile_id : ""
          KMS_JWT_KEY_ARN              = var.kms_jwt_es256_key_arn
          KMS_CRYPTO_SHREDDING_KEY_ARN = var.kms_crypto_shredding_key_arn
          DYNAMODB_AUTH_TABLE_ARN      = var.dynamodb_auth_table_arn
        }) : { name = k, value = v }
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.services[each.key].name
          "awslogs-region"        = data.aws_region.current.region
          "awslogs-stream-prefix" = "app"
        }
      }

      healthCheck = {
        command     = ["CMD-SHELL", "curl -f http://localhost:${var.container_port}/healthz || exit 1"]
        interval    = 15
        timeout     = 5
        retries     = 3
        startPeriod = 10
      }
    },
    # OpenTelemetry ADOT Sidecar Container per ADR-010
    {
      name      = "aws-otel-collector"
      image     = var.adot_image_uri
      essential = false
      cpu       = 256
      memory    = 512

      environment = [
        { name = "AWS_REGION", value = data.aws_region.current.region },
        { name = "AOT_CONFIG_CONTENT", value = local.otel_collector_config }
      ]

      portMappings = [
        { containerPort = 4317, hostPort = 4317, protocol = "tcp" },
        { containerPort = 4318, hostPort = 4318, protocol = "tcp" },
        { containerPort = 2000, hostPort = 2000, protocol = "udp" }
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.adot.name
          "awslogs-region"        = data.aws_region.current.region
          "awslogs-stream-prefix" = "adot"
        }
      }
    }
  ])

  tags = merge(local.common_tags, {
    Name        = "${local.cluster_full_name}-${each.key}-taskdef"
    ServiceRole = each.key
  })
}

resource "aws_ecs_service" "services" {
  for_each = var.services_config

  name                              = "${local.cluster_full_name}-${each.key}"
  cluster                           = aws_ecs_cluster.main.id
  task_definition                   = aws_ecs_task_definition.services[each.key].arn
  desired_count                     = each.value.min
  launch_type                       = "FARGATE"
  platform_version                  = "LATEST"
  health_check_grace_period_seconds = 30

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.ecs_tasks.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.services[each.key].arn
    container_name   = "app"
    container_port   = var.container_port
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  deployment_controller {
    type = var.enable_canary_deployment ? "CODE_DEPLOY" : "ECS"
  }

  lifecycle {
    ignore_changes = [desired_count, task_definition, load_balancer]
  }

  depends_on = [
    aws_lb_listener.http,
    aws_lb_listener_rule.services
  ]

  tags = merge(local.common_tags, {
    Name        = "${local.cluster_full_name}-${each.key}"
    ServiceRole = each.key
  })
}

# ---------------------------------------------------------------------------------------------------------------------
# 8. Service Autoscaling (Target Tracking: CPU 55% + ALB Request Count per Target)
# ---------------------------------------------------------------------------------------------------------------------

resource "aws_appautoscaling_target" "services" {
  for_each = var.services_config

  max_capacity       = each.value.max
  min_capacity       = each.value.min
  resource_id        = "service/${aws_ecs_cluster.main.name}/${aws_ecs_service.services[each.key].name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}

resource "aws_appautoscaling_policy" "services_cpu" {
  for_each = var.services_config

  name               = "${local.cluster_full_name}-${each.key}-cpu-target-tracking"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.services[each.key].resource_id
  scalable_dimension = aws_appautoscaling_target.services[each.key].scalable_dimension
  service_namespace  = aws_appautoscaling_target.services[each.key].service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
    target_value       = var.cpu_target_utilization
    scale_in_cooldown  = 300
    scale_out_cooldown = 60
  }
}

resource "aws_appautoscaling_policy" "services_alb_requests" {
  for_each = var.services_config

  name               = "${local.cluster_full_name}-${each.key}-alb-requests-tracking"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.services[each.key].resource_id
  scalable_dimension = aws_appautoscaling_target.services[each.key].scalable_dimension
  service_namespace  = aws_appautoscaling_target.services[each.key].service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ALBRequestCountPerTarget"
      resource_label         = "${aws_lb.main.arn_suffix}/${aws_lb_target_group.services[each.key].arn_suffix}"
    }
    # ALBRequestCountPerTarget target is count per target per minute: rps_target * 60
    target_value       = each.value.rps_target * 60
    scale_in_cooldown  = 300
    scale_out_cooldown = 60
  }
}

# Predictive Scheduled Scaling (Section 3.5: Pre-warm to 80% peak at 17:30 UTC / 18:30 CET, cooldown at 23:00 UTC)
resource "aws_appautoscaling_scheduled_action" "services_prewarm" {
  for_each = var.enable_scheduled_scaling ? {
    for k, v in var.services_config : k => v
    if k == "stats" || k == "auth"
  } : {}

  name               = "${local.cluster_full_name}-${each.key}-scheduled-prewarm"
  service_namespace  = aws_appautoscaling_target.services[each.key].service_namespace
  resource_id        = aws_appautoscaling_target.services[each.key].resource_id
  scalable_dimension = aws_appautoscaling_target.services[each.key].scalable_dimension
  schedule           = "cron(30 17 * * ? *)"
  timezone           = "Europe/Warsaw"

  scalable_target_action {
    min_capacity = max(each.value.min, floor(each.value.max * 0.8))
  }
}

resource "aws_appautoscaling_scheduled_action" "services_cooldown" {
  for_each = var.enable_scheduled_scaling ? {
    for k, v in var.services_config : k => v
    if k == "stats" || k == "auth"
  } : {}

  name               = "${local.cluster_full_name}-${each.key}-scheduled-cooldown"
  service_namespace  = aws_appautoscaling_target.services[each.key].service_namespace
  resource_id        = aws_appautoscaling_target.services[each.key].resource_id
  scalable_dimension = aws_appautoscaling_target.services[each.key].scalable_dimension
  schedule           = "cron(0 23 * * ? *)"
  timezone           = "Europe/Warsaw"

  scalable_target_action {
    min_capacity = each.value.min
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# 9. Batch Upsert Workers (Write-Behind SQS -> Aurora co 2 s per ADR-005)
# ---------------------------------------------------------------------------------------------------------------------

resource "aws_ecs_task_definition" "workers" {
  for_each = var.workers_config

  family                   = "${local.cluster_full_name}-worker-${each.key}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = tostring(each.value.cpu)
  memory                   = tostring(each.value.memory)
  execution_role_arn       = aws_iam_role.execution_role.arn
  task_role_arn            = aws_iam_role.task_role.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"
  }

  container_definitions = jsonencode([
    # Primary Worker Container
    {
      name      = "worker"
      image     = var.container_image_uri
      essential = true
      cpu       = each.value.cpu - 256
      memory    = each.value.memory - 512

      environment = [
        for k, v in merge(var.environment_variables, {
          SERVICE_ROLE                = "worker-${each.key}"
          SQS_QUEUE_URL               = each.value.sqs_queue_url
          BATCH_SIZE                  = tostring(each.value.batch_size)
          FLUSH_WINDOW_SEC            = tostring(each.value.flush_window_sec)
          CLUSTER_NAME                = var.cluster_name
          ENVIRONMENT                 = var.environment
          AWS_REGION                  = data.aws_region.current.region
          OTEL_EXPORTER_OTLP_ENDPOINT = "http://127.0.0.1:4317"
          OTEL_SERVICE_NAME           = "${local.cluster_full_name}-worker-${each.key}"
        }) : { name = k, value = v }
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.workers[each.key].name
          "awslogs-region"        = data.aws_region.current.region
          "awslogs-stream-prefix" = "worker"
        }
      }
    },
    # OpenTelemetry ADOT Sidecar Container
    {
      name      = "aws-otel-collector"
      image     = var.adot_image_uri
      essential = false
      cpu       = 256
      memory    = 512

      environment = [
        { name = "AWS_REGION", value = data.aws_region.current.region },
        { name = "AOT_CONFIG_CONTENT", value = local.otel_collector_config }
      ]

      portMappings = [
        { containerPort = 4317, hostPort = 4317, protocol = "tcp" },
        { containerPort = 4318, hostPort = 4318, protocol = "tcp" },
        { containerPort = 2000, hostPort = 2000, protocol = "udp" }
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.adot.name
          "awslogs-region"        = data.aws_region.current.region
          "awslogs-stream-prefix" = "adot"
        }
      }
    }
  ])

  tags = merge(local.common_tags, {
    Name        = "${local.cluster_full_name}-worker-${each.key}-taskdef"
    ServiceRole = "worker-${each.key}"
  })
}

resource "aws_ecs_service" "workers" {
  for_each = var.workers_config

  name             = "${local.cluster_full_name}-worker-${each.key}"
  cluster          = aws_ecs_cluster.main.id
  task_definition  = aws_ecs_task_definition.workers[each.key].arn
  desired_count    = each.value.min
  launch_type      = "FARGATE"
  platform_version = "LATEST"

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.ecs_tasks.id]
    assign_public_ip = false
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  lifecycle {
    ignore_changes = [desired_count]
  }

  tags = merge(local.common_tags, {
    Name        = "${local.cluster_full_name}-worker-${each.key}"
    ServiceRole = "worker-${each.key}"
  })
}

resource "aws_appautoscaling_target" "workers" {
  for_each = var.workers_config

  max_capacity       = each.value.max
  min_capacity       = each.value.min
  resource_id        = "service/${aws_ecs_cluster.main.name}/${aws_ecs_service.workers[each.key].name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}

resource "aws_appautoscaling_policy" "workers_cpu" {
  for_each = var.workers_config

  name               = "${local.cluster_full_name}-worker-${each.key}-cpu-tracking"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.workers[each.key].resource_id
  scalable_dimension = aws_appautoscaling_target.workers[each.key].scalable_dimension
  service_namespace  = aws_appautoscaling_target.workers[each.key].service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
    target_value       = var.cpu_target_utilization
    scale_in_cooldown  = 300
    scale_out_cooldown = 60
  }
}
