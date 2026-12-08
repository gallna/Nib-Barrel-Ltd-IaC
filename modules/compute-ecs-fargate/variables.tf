variable "environment" {
  type        = string
  description = "Deployment environment name (e.g. perf-opt, prod, staging)"
}

variable "project" {
  type        = string
  description = "Project prefix identifier"
  default     = "gm"
}

variable "cluster_name" {
  type        = string
  description = "Name identifier for the ECS cluster and related resources (e.g. api-1, api-3)"
}

variable "vpc_id" {
  type        = string
  description = "VPC ID where ALB and ECS tasks are deployed"
}

variable "public_subnet_ids" {
  type        = list(string)
  description = "List of public subnet IDs for the Application Load Balancer"
}

variable "private_subnet_ids" {
  type        = list(string)
  description = "List of private application subnet IDs for ECS Fargate tasks"
}

variable "services_config" {
  type = map(object({
    cpu        = number
    memory     = number
    min        = number
    max        = number
    rps_target = number
    path       = string
  }))
  description = "Map of ECS HTTP services configurations (cpu, memory, min, max, rps_target, path)"
  default     = {}
}

variable "workers_config" {
  type = map(object({
    cpu              = number
    memory           = number
    min              = number
    max              = number
    sqs_queue_url    = string
    sqs_queue_arn    = string
    batch_size       = number
    flush_window_sec = number
  }))
  description = "Map of ECS background worker configurations (e.g. SQS -> Aurora Batch Upsert)"
  default     = {}
}

variable "container_image_uri" {
  type        = string
  description = "ECR or container image URI for the application container"
}

variable "adot_image_uri" {
  type        = string
  description = "Image URI for OpenTelemetry ADOT Collector sidecar"
  default     = "public.ecr.aws/aws-observability/aws-otel-collector:v0.40.0"
}

variable "container_port" {
  type        = number
  description = "Port exposed by the application container"
  default     = 8080
}

variable "environment_variables" {
  type        = map(string)
  description = "Environment variables passed to the application container (RDS Proxy, Valkey, SQS, etc.)"
  default     = {}
}

variable "amp_remote_write_endpoint" {
  type        = string
  description = "Amazon Managed Prometheus remote write endpoint for ADOT collector export"
  default     = ""
}

variable "waf_web_acl_arn" {
  type        = string
  description = "ARN of AWS WAFv2 Web ACL to associate with the ALB"
  default     = ""
}

variable "enable_canary_deployment" {
  type        = bool
  description = "Flag to enable AWS CodeDeploy Canary deployment controller on ECS services"
  default     = false
}

variable "alb_ingress_cidr_blocks" {
  type        = list(string)
  description = "List of CIDR blocks permitted to reach ALB"
  default     = ["0.0.0.0/0"]
}

variable "deregistration_delay" {
  type        = number
  description = "Target group deregistration delay in seconds"
  default     = 15
}

variable "cpu_target_utilization" {
  type        = number
  description = "Target CPU utilization percentage for autoscaling"
  default     = 55.0
}

variable "alb_drop_invalid_header_fields" {
  type        = bool
  description = "Indicates whether HTTP headers with invalid header fields are removed by the load balancer"
  default     = true
}

variable "service_domain" {
  type        = string
  description = "Service domain tag value"
  default     = "gaming"
}

variable "service_path" {
  type        = string
  description = "Service path tag value"
  default     = "stats"
}

variable "owner_squad" {
  type        = string
  description = "Owner squad tag value"
  default     = "core-platform"
}

variable "data_classification" {
  type        = string
  description = "Data classification tag value"
  default     = "confidential"
}

variable "backup_tier" {
  type        = string
  description = "Backup tier tag value"
  default     = "critical-dr"
}

variable "kms_jwt_es256_key_arn" {
  type        = string
  description = "ARN of KMS Asymmetric Key for ES256 JWT Token Signing and Verification (ADR-006)"
  default     = ""
}

variable "kms_crypto_shredding_key_arn" {
  type        = string
  description = "ARN of Multi-Region KMS key for Player PII Crypto-Shredding (GDPR Art. 17)"
  default     = ""
}

variable "dynamodb_auth_table_arn" {
  type        = string
  description = "ARN of DynamoDB Auth sessions table for task role IAM policy"
  default     = ""
}

variable "enable_appconfig" {
  type        = bool
  description = "Enable AWS AppConfig LiveOps configuration and Load Shedding management"
  default     = true
}

variable "enable_scheduled_scaling" {
  type        = bool
  description = "Enable predictive scheduled scaling pre-warming (80% peak at 17:30 UTC per Section 3.5)"
  default     = true
}

variable "canary_deployment_config_name" {
  type        = string
  description = "AWS CodeDeploy deployment configuration name for Canary deployments"
  default     = "CodeDeployDefault.ECSCanary10Percent5Minutes"
}

variable "alb_test_listener_port" {
  type        = number
  description = "ALB port for CodeDeploy test traffic route"
  default     = 8080
}
