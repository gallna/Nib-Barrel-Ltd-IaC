terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = "eu-central-1"
  default_tags {
    tags = {
      Environment        = "perf-opt"
      ServiceDomain      = "platform"
      ServicePath        = "shared"
      OwnerSquad         = "core-platform"
      DataClassification = "confidential"
      BackupTier         = "critical-dr"
      ManagedBy          = "opentofu"
      StateLayer         = "00-foundation"
    }
  }
}

provider "aws" {
  alias  = "dr"
  region = var.dr_region
  default_tags {
    tags = {
      Environment        = "perf-opt"
      ServiceDomain      = "platform"
      ServicePath        = "shared"
      OwnerSquad         = "core-platform"
      DataClassification = "confidential"
      BackupTier         = "critical-dr"
      ManagedBy          = "opentofu"
      StateLayer         = "00-foundation"
    }
  }
}

provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
  default_tags {
    tags = {
      Environment        = "perf-opt"
      ServiceDomain      = "platform"
      ServicePath        = "shared"
      OwnerSquad         = "core-platform"
      DataClassification = "confidential"
      BackupTier         = "critical-dr"
      ManagedBy          = "opentofu"
      StateLayer         = "00-foundation"
    }
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# 1. Foundation Layer (00-foundation)
# ---------------------------------------------------------------------------------------------------------------------
module "foundation" {
  source = "../../modules/foundation"

  environment           = "perf-opt"
  project               = "gm"
  create_organization   = false
  enable_service_quotas = var.enable_service_quotas
  enable_dr_replicas    = var.enable_dr_replicas
  github_org            = "Nib-Barrel-Ltd"
  github_repo           = "Nib-Barrel-Ltd-IaC"

  providers = {
    aws    = aws
    aws.dr = aws.dr
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# 2. Network & VPC Layer (01-network-edge) - Primary Region (eu-central-1)
# ---------------------------------------------------------------------------------------------------------------------
module "vpc_core_gaming_primary" {
  source = "../../modules/network-vpc"

  environment                   = "perf-opt"
  project                       = "gm"
  vpc_name                      = "core-gaming"
  vpc_cidr                      = "10.10.0.0/16"
  azs                           = ["eu-central-1a", "eu-central-1b", "eu-central-1c"]
  nat_eip_count_per_az          = 2
  kms_key_arn                   = module.foundation.kms_general_primary_arn
  manage_default_security_group = var.manage_default_security_group

  service_domain      = "platform"
  service_path        = "shared"
  owner_squad         = "core-platform"
  data_classification = "confidential"
  backup_tier         = "critical-dr"
}

module "vpc_standard_gaming_primary" {
  source = "../../modules/network-vpc"

  environment                   = "perf-opt"
  project                       = "gm"
  vpc_name                      = "standard-gaming"
  vpc_cidr                      = "10.11.0.0/16"
  azs                           = ["eu-central-1a", "eu-central-1b", "eu-central-1c"]
  nat_eip_count_per_az          = 2
  kms_key_arn                   = module.foundation.kms_general_primary_arn
  manage_default_security_group = var.manage_default_security_group

  service_domain      = "platform"
  service_path        = "shared"
  owner_squad         = "core-platform"
  data_classification = "confidential"
  backup_tier         = "critical-dr"
}

# ---------------------------------------------------------------------------------------------------------------------
# 3. Network & VPC Layer (01-network-edge) - DR Region (eu-west-1)
# ---------------------------------------------------------------------------------------------------------------------
module "vpc_core_gaming_dr" {
  source = "../../modules/network-vpc"

  environment                   = "perf-opt"
  project                       = "gm"
  vpc_name                      = "core-gaming-dr"
  vpc_cidr                      = "10.20.0.0/16"
  azs                           = var.dr_availability_zones
  nat_eip_count_per_az          = 2
  kms_key_arn                   = module.foundation.kms_general_dr_arn
  manage_default_security_group = var.manage_default_security_group

  service_domain      = "platform"
  service_path        = "shared"
  owner_squad         = "core-platform"
  data_classification = "confidential"
  backup_tier         = "critical-dr"

  providers = {
    aws = aws.dr
  }
}

module "vpc_standard_gaming_dr" {
  source = "../../modules/network-vpc"

  environment                   = "perf-opt"
  project                       = "gm"
  vpc_name                      = "standard-gaming-dr"
  vpc_cidr                      = "10.21.0.0/16"
  azs                           = var.dr_availability_zones
  nat_eip_count_per_az          = 2
  kms_key_arn                   = module.foundation.kms_general_dr_arn
  manage_default_security_group = var.manage_default_security_group

  service_domain      = "platform"
  service_path        = "shared"
  owner_squad         = "core-platform"
  data_classification = "confidential"
  backup_tier         = "critical-dr"

  providers = {
    aws = aws.dr
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# 4. Edge Routing Layer (Global Accelerator, Route 53 ARC, CloudFront, WAF)
# ---------------------------------------------------------------------------------------------------------------------
module "edge_routing" {
  source = "../../modules/edge-routing"

  environment         = "perf-opt"
  project             = "gm"
  api_keys            = ["api_1", "api_2", "api_3", "api_4"]
  waf_rate_limit_5min = 3000

  primary_alb_arns = {
    api_1 = "arn:aws:elasticloadbalancing:eu-central-1:123456789012:loadbalancer/app/gm-perf-opt-euc1-api1-alb/1234567890abcdef"
    api_2 = "arn:aws:elasticloadbalancing:eu-central-1:123456789012:loadbalancer/app/gm-perf-opt-euc1-api2-alb/1234567890abcdef"
    api_3 = "arn:aws:elasticloadbalancing:eu-central-1:123456789012:loadbalancer/app/gm-perf-opt-euc1-api3-alb/1234567890abcdef"
    api_4 = "arn:aws:elasticloadbalancing:eu-central-1:123456789012:loadbalancer/app/gm-perf-opt-euc1-api4-alb/1234567890abcdef"
    web   = "arn:aws:elasticloadbalancing:eu-central-1:123456789012:loadbalancer/app/gm-perf-opt-euc1-web-alb/1234567890abcdef"
  }

  dr_alb_arns = {
    api_1 = "arn:aws:elasticloadbalancing:eu-west-1:123456789012:loadbalancer/app/gm-perf-opt-euw1-api1-alb/1234567890abcdef"
    api_2 = "arn:aws:elasticloadbalancing:eu-west-1:123456789012:loadbalancer/app/gm-perf-opt-euw1-api2-alb/1234567890abcdef"
    api_3 = "arn:aws:elasticloadbalancing:eu-west-1:123456789012:loadbalancer/app/gm-perf-opt-euw1-api3-alb/1234567890abcdef"
    api_4 = "arn:aws:elasticloadbalancing:eu-west-1:123456789012:loadbalancer/app/gm-perf-opt-euw1-api4-alb/1234567890abcdef"
    web   = "arn:aws:elasticloadbalancing:eu-west-1:123456789012:loadbalancer/app/gm-perf-opt-euw1-web-alb/1234567890abcdef"
  }

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# 5. Observability & Security Skeleton (AMP, AMG, SNS Alerts)
# ---------------------------------------------------------------------------------------------------------------------
module "observability_security" {
  source = "../../modules/observability-security"

  environment              = "perf-opt"
  enable_chaos_experiments = true
}

# ---------------------------------------------------------------------------------------------------------------------
# 6. Data Layer (02-data-stateful) - Aurora Global
# ---------------------------------------------------------------------------------------------------------------------
locals {
  aurora_configs = {
    api_1 = { engine = "aurora-postgresql", version = "16.4", pri_class = "db.r8g.16xlarge", rd_class = "db.r8g.12xlarge", rd_count = 2, dr_class = "db.r8g.16xlarge" }
    api_2 = { engine = "aurora-postgresql", version = "16.4", pri_class = "db.r8g.xlarge", rd_class = "db.r8g.xlarge", rd_count = 1, dr_class = "db.r8g.xlarge" }
    api_3 = { engine = "aurora-postgresql", version = "16.4", pri_class = "db.r8g.12xlarge", rd_class = "db.r8g.8xlarge", rd_count = 2, dr_class = "db.r8g.12xlarge" }
    api_4 = { engine = "aurora-mysql", version = "8.0.mysql_aurora.3.07.1", pri_class = "db.r8g.4xlarge", rd_class = "db.r8g.4xlarge", rd_count = 1, dr_class = "db.r8g.4xlarge" }
  }

  valkey_configs = {
    api_1 = { node = "cache.r7g.2xlarge", shards = 6, replicas = 2 }
    api_2 = { node = "cache.r7g.large", shards = 1, replicas = 2 }
    api_3 = { node = "cache.r7g.2xlarge", shards = 4, replicas = 2 }
    api_4 = { node = "cache.r7g.xlarge", shards = 2, replicas = 2 }
  }
}

module "aurora_global" {
  for_each = local.aurora_configs
  source   = "../../modules/data-aurora-global"

  api_key                = each.key
  engine                 = each.value.engine
  engine_version         = each.value.version
  primary_instance_class = each.value.pri_class
  reader_instance_class  = each.value.rd_class
  reader_count           = each.value.rd_count
  dr_instance_class      = each.value.dr_class

  primary_subnet_ids = module.vpc_core_gaming_primary.isolated_data_subnet_ids
  dr_subnet_ids      = module.vpc_core_gaming_dr.isolated_data_subnet_ids
  kms_key_arn        = module.foundation.kms_general_primary_arn
  environment        = "perf-opt"

  providers = {
    aws    = aws
    aws.dr = aws.dr
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# 7. Data Layer (02-data-stateful) - Valkey & DynamoDB
# ---------------------------------------------------------------------------------------------------------------------
module "valkey_dynamodb" {
  for_each = local.valkey_configs
  source   = "../../modules/data-valkey-dynamodb"

  api_key                   = each.key
  valkey_node_type          = each.value.node
  valkey_shards             = each.value.shards
  valkey_replicas_per_shard = each.value.replicas

  subnet_ids  = module.vpc_core_gaming_primary.isolated_data_subnet_ids
  kms_key_arn = module.foundation.kms_general_primary_arn
  environment = "perf-opt"

  # Singleton flag for Auth/Crypto/BI: we enable it only on api_1 to avoid duplication
  create_auth_global_table = each.key == "api_1"
}

# ---------------------------------------------------------------------------------------------------------------------
# 8. CloudWatch Metric Streams for AMP/AMG Integration
# ---------------------------------------------------------------------------------------------------------------------
resource "aws_cloudwatch_metric_stream" "amp_stream" {
  name          = "amp-metrics-stream-perf-opt"
  role_arn      = aws_iam_role.metric_stream_role.arn
  firehose_arn  = aws_kinesis_firehose_delivery_stream.amp_firehose.arn
  output_format = "opentelemetry0.7"

  include_filter {
    namespace = "AWS/RDS"
  }
  include_filter {
    namespace = "AWS/ElastiCache"
  }
  include_filter {
    namespace = "AWS/DynamoDB"
  }
  include_filter {
    namespace = "AWS/SQS"
  }
}

resource "aws_iam_role" "metric_stream_role" {
  name = "metric-stream-role-perf-opt"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "streams.metrics.cloudwatch.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_s3_bucket" "amp_firehose_backup" {
  bucket = "gm-perf-opt-amp-firehose-backup-${data.aws_caller_identity.current.account_id}"
}

data "aws_caller_identity" "current" {}

resource "aws_kinesis_firehose_delivery_stream" "amp_firehose" {
  name        = "amp-firehose-perf-opt"
  destination = "http_endpoint"

  http_endpoint_configuration {
    url      = "https://aps-workspaces.eu-central-1.amazonaws.com/workspaces/dummy-amp-id/api/v1/remote_write"
    name     = "AMP"
    role_arn = aws_iam_role.firehose_amp_role.arn

    s3_configuration {
      role_arn           = aws_iam_role.firehose_amp_role.arn
      bucket_arn         = aws_s3_bucket.amp_firehose_backup.arn
      buffering_size     = 5
      buffering_interval = 300
    }
  }
}

resource "aws_iam_role" "firehose_amp_role" {
  name = "firehose-amp-role-perf-opt"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "firehose.amazonaws.com"
        }
      }
    ]
  })
}
