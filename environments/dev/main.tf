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
  s3_use_path_style = true
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
  skip_region_validation      = true
  endpoints {
    apigateway     = var.aws_gateway_endpoint
    apigatewayv2   = var.aws_gateway_endpoint
    cloudformation = var.aws_gateway_endpoint
    cloudwatch     = var.aws_gateway_endpoint
    dynamodb       = var.aws_gateway_endpoint
    ec2            = var.aws_gateway_endpoint
    es             = var.aws_gateway_endpoint
    elasticache    = var.aws_gateway_endpoint
    firehose       = var.aws_gateway_endpoint
    iam            = var.aws_gateway_endpoint
    kinesis        = var.aws_gateway_endpoint
    lambda         = var.aws_gateway_endpoint
    rds            = var.aws_gateway_endpoint
    redshift       = var.aws_gateway_endpoint
    route53        = var.aws_gateway_endpoint
    s3             = var.aws_gateway_endpoint
    secretsmanager = var.aws_gateway_endpoint
    ses            = var.aws_gateway_endpoint
    sns            = var.aws_gateway_endpoint
    sqs            = var.aws_gateway_endpoint
    ssm            = var.aws_gateway_endpoint
    stepfunctions  = var.aws_gateway_endpoint
    sts            = var.aws_gateway_endpoint
  }
  default_tags {
    tags = {
      Environment        = "dev"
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
  s3_use_path_style = true
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
  skip_region_validation      = true
  endpoints {
    apigateway     = var.aws_gateway_endpoint
    apigatewayv2   = var.aws_gateway_endpoint
    cloudformation = var.aws_gateway_endpoint
    cloudwatch     = var.aws_gateway_endpoint
    dynamodb       = var.aws_gateway_endpoint
    ec2            = var.aws_gateway_endpoint
    es             = var.aws_gateway_endpoint
    elasticache    = var.aws_gateway_endpoint
    firehose       = var.aws_gateway_endpoint
    iam            = var.aws_gateway_endpoint
    kinesis        = var.aws_gateway_endpoint
    lambda         = var.aws_gateway_endpoint
    rds            = var.aws_gateway_endpoint
    redshift       = var.aws_gateway_endpoint
    route53        = var.aws_gateway_endpoint
    s3             = var.aws_gateway_endpoint
    secretsmanager = var.aws_gateway_endpoint
    ses            = var.aws_gateway_endpoint
    sns            = var.aws_gateway_endpoint
    sqs            = var.aws_gateway_endpoint
    ssm            = var.aws_gateway_endpoint
    stepfunctions  = var.aws_gateway_endpoint
    sts            = var.aws_gateway_endpoint
  }
  default_tags {
    tags = {
      Environment        = "dev"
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
  s3_use_path_style = true
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
  skip_region_validation      = true
  endpoints {
    apigateway     = var.aws_gateway_endpoint
    apigatewayv2   = var.aws_gateway_endpoint
    cloudformation = var.aws_gateway_endpoint
    cloudwatch     = var.aws_gateway_endpoint
    dynamodb       = var.aws_gateway_endpoint
    ec2            = var.aws_gateway_endpoint
    es             = var.aws_gateway_endpoint
    elasticache    = var.aws_gateway_endpoint
    firehose       = var.aws_gateway_endpoint
    iam            = var.aws_gateway_endpoint
    kinesis        = var.aws_gateway_endpoint
    lambda         = var.aws_gateway_endpoint
    rds            = var.aws_gateway_endpoint
    redshift       = var.aws_gateway_endpoint
    route53        = var.aws_gateway_endpoint
    s3             = var.aws_gateway_endpoint
    secretsmanager = var.aws_gateway_endpoint
    ses            = var.aws_gateway_endpoint
    sns            = var.aws_gateway_endpoint
    sqs            = var.aws_gateway_endpoint
    ssm            = var.aws_gateway_endpoint
    stepfunctions  = var.aws_gateway_endpoint
    sts            = var.aws_gateway_endpoint
  }
  default_tags {
    tags = {
      Environment        = "dev"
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

  environment           = "dev"
  project               = "gm"
  create_organization   = false
  enable_audit_logging  = false
  enable_service_quotas = var.enable_service_quotas
  enable_dr_replicas    = false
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

  environment                   = "dev"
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

  environment                   = "dev"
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

  environment                   = "dev"
  project                       = "gm"
  vpc_name                      = "core-gaming-dr"
  vpc_cidr                      = "10.20.0.0/16"
  azs                           = var.dr_availability_zones
  nat_eip_count_per_az          = 2
  kms_key_arn                   = null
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

  environment                   = "dev"
  project                       = "gm"
  vpc_name                      = "standard-gaming-dr"
  vpc_cidr                      = "10.21.0.0/16"
  azs                           = var.dr_availability_zones
  nat_eip_count_per_az          = 2
  kms_key_arn                   = null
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

  environment         = "dev"
  project             = "gm"
  api_keys            = ["api_1", "api_2", "api_3", "api_4"]
  waf_rate_limit_5min = 150

  primary_alb_arns = {
    api_1 = "arn:aws:elasticloadbalancing:eu-central-1:123456789012:loadbalancer/app/gm-dev-euc1-api1-alb/1234567890abcdef"
    api_2 = "arn:aws:elasticloadbalancing:eu-central-1:123456789012:loadbalancer/app/gm-dev-euc1-api2-alb/1234567890abcdef"
    api_3 = "arn:aws:elasticloadbalancing:eu-central-1:123456789012:loadbalancer/app/gm-dev-euc1-api3-alb/1234567890abcdef"
    api_4 = "arn:aws:elasticloadbalancing:eu-central-1:123456789012:loadbalancer/app/gm-dev-euc1-api4-alb/1234567890abcdef"
    web   = "arn:aws:elasticloadbalancing:eu-central-1:123456789012:loadbalancer/app/gm-dev-euc1-web-alb/1234567890abcdef"
  }

  dr_alb_arns = {
    api_1 = "arn:aws:elasticloadbalancing:eu-west-1:123456789012:loadbalancer/app/gm-dev-euw1-api1-alb/1234567890abcdef"
    api_2 = "arn:aws:elasticloadbalancing:eu-west-1:123456789012:loadbalancer/app/gm-dev-euw1-api2-alb/1234567890abcdef"
    api_3 = "arn:aws:elasticloadbalancing:eu-west-1:123456789012:loadbalancer/app/gm-dev-euw1-api3-alb/1234567890abcdef"
    api_4 = "arn:aws:elasticloadbalancing:eu-west-1:123456789012:loadbalancer/app/gm-dev-euw1-api4-alb/1234567890abcdef"
    web   = "arn:aws:elasticloadbalancing:eu-west-1:123456789012:loadbalancer/app/gm-dev-euw1-web-alb/1234567890abcdef"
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

  environment                 = "dev"
  enable_chaos_experiments    = false
  enable_compliance_framework = var.enable_compliance_framework
}

# ---------------------------------------------------------------------------------------------------------------------
# 6. Data Layer (02-data-stateful) - Aurora Global
# ---------------------------------------------------------------------------------------------------------------------
locals {
  aurora_configs = {
    api_1 = { engine = "aurora-postgresql", version = "16.4", pri_class = "db.t4g.medium", rd_class = "db.t4g.medium", rd_count = 0, dr_class = "db.t4g.medium" }
    api_2 = { engine = "aurora-postgresql", version = "16.4", pri_class = "db.t4g.medium", rd_class = "db.t4g.medium", rd_count = 0, dr_class = "db.t4g.medium" }
    api_3 = { engine = "aurora-postgresql", version = "16.4", pri_class = "db.t4g.medium", rd_class = "db.t4g.medium", rd_count = 0, dr_class = "db.t4g.medium" }
    api_4 = { engine = "aurora-mysql", version = "8.0.mysql_aurora.3.07.1", pri_class = "db.t4g.medium", rd_class = "db.t4g.medium", rd_count = 0, dr_class = "db.t4g.medium" }
  }

  valkey_configs = {
    api_1 = { node = "cache.t4g.micro", shards = 1, replicas = 0 }
    api_2 = { node = "cache.t4g.micro", shards = 1, replicas = 0 }
    api_3 = { node = "cache.t4g.micro", shards = 1, replicas = 0 }
    api_4 = { node = "cache.t4g.micro", shards = 1, replicas = 0 }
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
  environment        = "dev"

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
  environment = "dev"

  # Singleton flag for Auth/Crypto/BI: we enable it only on api_1 to avoid duplication
  create_auth_global_table = each.key == "api_1"
}

# ---------------------------------------------------------------------------------------------------------------------
# 8. CloudWatch Metric Streams for AMP/AMG Integration
# ---------------------------------------------------------------------------------------------------------------------
resource "aws_cloudwatch_metric_stream" "amp_stream" {
  name          = "amp-metrics-stream-dev"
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
  name = "metric-stream-role-dev"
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
  bucket = "gm-dev-amp-firehose-backup-${data.aws_caller_identity.current.account_id}"
}

data "aws_caller_identity" "current" {}

resource "aws_kinesis_firehose_delivery_stream" "amp_firehose" {
  name        = "amp-firehose-dev"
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
  name = "firehose-amp-role-dev"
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

# ---------------------------------------------------------------------------------------------------------------------
# 9. Compute Layer (03-compute-apps) - Milestone 4: Full Compute Layer (13 Services across 5 Clusters)
# Architecture Decisions: ADR-003, ADR-006, ADR-007, ADR-011
# Sizing Model: Peak 46 313 RPS, 93 tasks min, up to 273 tasks max at peak
# ---------------------------------------------------------------------------------------------------------------------
locals {
  ecs_clusters = {
    # -------------------------------------------------------------------------
    # Cluster 1: API #1 (Pythodorus 3 - 75M MAU)
    # -------------------------------------------------------------------------
    api_1 = {
      cluster_name    = "api-1"
      vpc_id          = module.vpc_core_gaming_primary.vpc_id
      public_subnets  = module.vpc_core_gaming_primary.public_subnet_ids
      private_subnets = module.vpc_core_gaming_primary.private_app_subnet_ids
      services = {
        # /stats: 21 527 Peak RPS (Min 24, Max 90 tasks, target 350 RPS/task)
        stats = {
          cpu        = 2048
          memory     = 4096
          min        = 1
          max        = 4
          rps_target = 350
          path       = "/v1/stats/*"
        }
        # /auth: 2 274 Peak RPS (Min 6, Max 15 tasks, target 350 RPS/task)
        auth = {
          cpu        = 2048
          memory     = 4096
          min        = 1
          max        = 1
          rps_target = 350
          path       = "/v1/auth/*"
        }
        # /payments: 387 Peak RPS (Min 6, Max 12 tasks, target 180 RPS/task, SLO 99.99%)
        payments = {
          cpu        = 2048
          memory     = 4096
          min        = 1
          max        = 1
          rps_target = 180
          path       = "/v1/payments/*"
        }
      }
      workers = {
        # Write-Behind SQS -> Aurora Batch Upsert (co 2 s, do 500 rekordów) per ADR-005
        stats_batch_upsert = {
          cpu              = 2048
          memory           = 4096
          min              = 1
          max              = 1
          sqs_queue_url    = module.valkey_dynamodb["api_1"].stats_sqs_queue_url
          sqs_queue_arn    = module.valkey_dynamodb["api_1"].stats_sqs_queue_arn
          batch_size       = 500
          flush_window_sec = 2
        }
        # Transactional Outbox Worker per ADR-007
        transactional_outbox = {
          cpu              = 1024
          memory           = 2048
          min              = 1
          max              = 1
          sqs_queue_url    = ""
          sqs_queue_arn    = ""
          batch_size       = 100
          flush_window_sec = 1
        }
        # 3rd-Party Payments Reconciliation Worker per Section 6.1
        payments_reconciliation = {
          cpu              = 1024
          memory           = 2048
          min              = 1
          max              = 1
          sqs_queue_url    = module.valkey_dynamodb["api_1"].payments_reconciliation_queue_url
          sqs_queue_arn    = module.valkey_dynamodb["api_1"].payments_reconciliation_queue_arn
          batch_size       = 50
          flush_window_sec = 5
        }
      }
      env_vars = {
        VALKEY_ENDPOINT                 = module.valkey_dynamodb["api_1"].valkey_configuration_endpoint
        RDS_PROXY_RW_ENDPOINT           = module.aurora_global["api_1"].primary_rds_proxy_rw_endpoint
        RDS_PROXY_RO_ENDPOINT           = module.aurora_global["api_1"].primary_rds_proxy_ro_endpoint
        STATS_SQS_URL                   = module.valkey_dynamodb["api_1"].stats_sqs_queue_url
        PAYMENTS_RECONCILIATION_SQS_URL = module.valkey_dynamodb["api_1"].payments_reconciliation_queue_url
        DB_SECRET_ARN                   = module.aurora_global["api_1"].db_secret_arn
        AMP_WORKSPACE_ID                = module.observability_security.amp_workspace_id
        DYNAMODB_AUTH_TABLE             = module.valkey_dynamodb["api_1"].dynamodb_auth_table_name
      }
    }

    # -------------------------------------------------------------------------
    # Cluster 2: API #2 (Theognis per Megara - 1M MAU)
    # -------------------------------------------------------------------------
    api_2 = {
      cluster_name    = "api-2"
      vpc_id          = module.vpc_standard_gaming_primary.vpc_id
      public_subnets  = module.vpc_standard_gaming_primary.public_subnet_ids
      private_subnets = module.vpc_standard_gaming_primary.private_app_subnet_ids
      services = {
        # /stats: 668 Peak RPS (Min 3, Max 8 tasks, target 350 RPS/task)
        stats = {
          cpu        = 2048
          memory     = 4096
          min        = 1
          max        = 1
          rps_target = 350
          path       = "/v1/stats/*"
        }
        # /auth: 71 Peak RPS (Min 3, Max 6 tasks, target 350 RPS/task)
        auth = {
          cpu        = 2048
          memory     = 4096
          min        = 1
          max        = 1
          rps_target = 350
          path       = "/v1/auth/*"
        }
        # /payments: 12 Peak RPS (Min 3, Max 6 tasks, target 180 RPS/task, SLO 99.99%)
        payments = {
          cpu        = 2048
          memory     = 4096
          min        = 1
          max        = 1
          rps_target = 180
          path       = "/v1/payments/*"
        }
      }
      workers = {
        stats_batch_upsert = {
          cpu              = 1024
          memory           = 2048
          min              = 1
          max              = 1
          sqs_queue_url    = module.valkey_dynamodb["api_2"].stats_sqs_queue_url
          sqs_queue_arn    = module.valkey_dynamodb["api_2"].stats_sqs_queue_arn
          batch_size       = 100
          flush_window_sec = 2
        }
        transactional_outbox = {
          cpu              = 1024
          memory           = 2048
          min              = 1
          max              = 1
          sqs_queue_url    = ""
          sqs_queue_arn    = ""
          batch_size       = 50
          flush_window_sec = 2
        }
        payments_reconciliation = {
          cpu              = 1024
          memory           = 2048
          min              = 1
          max              = 1
          sqs_queue_url    = module.valkey_dynamodb["api_2"].payments_reconciliation_queue_url
          sqs_queue_arn    = module.valkey_dynamodb["api_2"].payments_reconciliation_queue_arn
          batch_size       = 20
          flush_window_sec = 5
        }
      }
      env_vars = {
        VALKEY_ENDPOINT                 = module.valkey_dynamodb["api_2"].valkey_configuration_endpoint
        RDS_PROXY_RW_ENDPOINT           = module.aurora_global["api_2"].primary_rds_proxy_rw_endpoint
        RDS_PROXY_RO_ENDPOINT           = module.aurora_global["api_2"].primary_rds_proxy_ro_endpoint
        STATS_SQS_URL                   = module.valkey_dynamodb["api_2"].stats_sqs_queue_url
        PAYMENTS_RECONCILIATION_SQS_URL = module.valkey_dynamodb["api_2"].payments_reconciliation_queue_url
        DB_SECRET_ARN                   = module.aurora_global["api_2"].db_secret_arn
        AMP_WORKSPACE_ID                = module.observability_security.amp_workspace_id
        DYNAMODB_AUTH_TABLE             = module.valkey_dynamodb["api_1"].dynamodb_auth_table_name
      }
    }

    # -------------------------------------------------------------------------
    # Cluster 3: API #3 (Agrippa Mosa + Mosa 2 - 52M MAU)
    # -------------------------------------------------------------------------
    api_3 = {
      cluster_name    = "api-3"
      vpc_id          = module.vpc_core_gaming_primary.vpc_id
      public_subnets  = module.vpc_core_gaming_primary.public_subnet_ids
      private_subnets = module.vpc_core_gaming_primary.private_app_subnet_ids
      services = {
        # /stats: 15 353 Peak RPS (Min 18, Max 65 tasks, target 350 RPS/task)
        stats = {
          cpu        = 2048
          memory     = 4096
          min        = 1
          max        = 3
          rps_target = 350
          path       = "/v1/stats/*"
        }
        # /auth: 1 622 Peak RPS (Min 6, Max 12 tasks, target 350 RPS/task)
        auth = {
          cpu        = 2048
          memory     = 4096
          min        = 1
          max        = 1
          rps_target = 350
          path       = "/v1/auth/*"
        }
        # /payments: 276 Peak RPS (Min 6, Max 10 tasks, target 180 RPS/task, SLO 99.99%)
        payments = {
          cpu        = 2048
          memory     = 4096
          min        = 1
          max        = 1
          rps_target = 180
          path       = "/v1/payments/*"
        }
      }
      workers = {
        stats_batch_upsert = {
          cpu              = 2048
          memory           = 4096
          min              = 1
          max              = 1
          sqs_queue_url    = module.valkey_dynamodb["api_3"].stats_sqs_queue_url
          sqs_queue_arn    = module.valkey_dynamodb["api_3"].stats_sqs_queue_arn
          batch_size       = 500
          flush_window_sec = 2
        }
        transactional_outbox = {
          cpu              = 1024
          memory           = 2048
          min              = 1
          max              = 1
          sqs_queue_url    = ""
          sqs_queue_arn    = ""
          batch_size       = 100
          flush_window_sec = 1
        }
        payments_reconciliation = {
          cpu              = 1024
          memory           = 2048
          min              = 1
          max              = 1
          sqs_queue_url    = module.valkey_dynamodb["api_3"].payments_reconciliation_queue_url
          sqs_queue_arn    = module.valkey_dynamodb["api_3"].payments_reconciliation_queue_arn
          batch_size       = 50
          flush_window_sec = 5
        }
      }
      env_vars = {
        VALKEY_ENDPOINT                 = module.valkey_dynamodb["api_3"].valkey_configuration_endpoint
        RDS_PROXY_RW_ENDPOINT           = module.aurora_global["api_3"].primary_rds_proxy_rw_endpoint
        RDS_PROXY_RO_ENDPOINT           = module.aurora_global["api_3"].primary_rds_proxy_ro_endpoint
        STATS_SQS_URL                   = module.valkey_dynamodb["api_3"].stats_sqs_queue_url
        PAYMENTS_RECONCILIATION_SQS_URL = module.valkey_dynamodb["api_3"].payments_reconciliation_queue_url
        DB_SECRET_ARN                   = module.aurora_global["api_3"].db_secret_arn
        AMP_WORKSPACE_ID                = module.observability_security.amp_workspace_id
        DYNAMODB_AUTH_TABLE             = module.valkey_dynamodb["api_1"].dynamodb_auth_table_name
      }
    }

    # -------------------------------------------------------------------------
    # Cluster 4: API #4 (Dienekes Plaza Android + Web API - 6M MAU)
    # -------------------------------------------------------------------------
    api_4 = {
      cluster_name    = "api-4"
      vpc_id          = module.vpc_standard_gaming_primary.vpc_id
      public_subnets  = module.vpc_standard_gaming_primary.public_subnet_ids
      private_subnets = module.vpc_standard_gaming_primary.private_app_subnet_ids
      services = {
        # /stats: 3 671 Peak RPS (Min 6, Max 20 tasks, target 350 RPS/task)
        stats = {
          cpu        = 2048
          memory     = 4096
          min        = 1
          max        = 1
          rps_target = 350
          path       = "/v1/stats/*"
        }
        # /auth: 388 Peak RPS (Min 3, Max 8 tasks, target 350 RPS/task)
        auth = {
          cpu        = 2048
          memory     = 4096
          min        = 1
          max        = 1
          rps_target = 350
          path       = "/v1/auth/*"
        }
        # /payments: 66 Peak RPS (Min 3, Max 6 tasks, target 180 RPS/task, SLO 99.99%)
        payments = {
          cpu        = 2048
          memory     = 4096
          min        = 1
          max        = 1
          rps_target = 180
          path       = "/v1/payments/*"
        }
      }
      workers = {
        stats_batch_upsert = {
          cpu              = 1024
          memory           = 2048
          min              = 1
          max              = 1
          sqs_queue_url    = module.valkey_dynamodb["api_4"].stats_sqs_queue_url
          sqs_queue_arn    = module.valkey_dynamodb["api_4"].stats_sqs_queue_arn
          batch_size       = 200
          flush_window_sec = 2
        }
        transactional_outbox = {
          cpu              = 1024
          memory           = 2048
          min              = 1
          max              = 1
          sqs_queue_url    = ""
          sqs_queue_arn    = ""
          batch_size       = 50
          flush_window_sec = 2
        }
        payments_reconciliation = {
          cpu              = 1024
          memory           = 2048
          min              = 1
          max              = 1
          sqs_queue_url    = module.valkey_dynamodb["api_4"].payments_reconciliation_queue_url
          sqs_queue_arn    = module.valkey_dynamodb["api_4"].payments_reconciliation_queue_arn
          batch_size       = 30
          flush_window_sec = 5
        }
      }
      env_vars = {
        VALKEY_ENDPOINT                 = module.valkey_dynamodb["api_4"].valkey_configuration_endpoint
        RDS_PROXY_RW_ENDPOINT           = module.aurora_global["api_4"].primary_rds_proxy_rw_endpoint
        RDS_PROXY_RO_ENDPOINT           = module.aurora_global["api_4"].primary_rds_proxy_ro_endpoint
        STATS_SQS_URL                   = module.valkey_dynamodb["api_4"].stats_sqs_queue_url
        PAYMENTS_RECONCILIATION_SQS_URL = module.valkey_dynamodb["api_4"].payments_reconciliation_queue_url
        DB_SECRET_ARN                   = module.aurora_global["api_4"].db_secret_arn
        AMP_WORKSPACE_ID                = module.observability_security.amp_workspace_id
        DYNAMODB_AUTH_TABLE             = module.valkey_dynamodb["api_1"].dynamodb_auth_table_name
      }
    }

    # -------------------------------------------------------------------------
    # Cluster 5: Web (Dienekes Plaza Web SSR / BFF - 1M MAU)
    # -------------------------------------------------------------------------
    web = {
      cluster_name    = "web"
      vpc_id          = module.vpc_standard_gaming_primary.vpc_id
      public_subnets  = module.vpc_standard_gaming_primary.public_subnet_ids
      private_subnets = module.vpc_standard_gaming_primary.private_app_subnet_ids
      services = {
        # frontend: 375 Peak RPS (Min 6, Max 15 tasks, target 180 RPS/task)
        frontend = {
          cpu        = 2048
          memory     = 4096
          min        = 1
          max        = 1
          rps_target = 180
          path       = "/*"
        }
      }
      workers = {}
      env_vars = {
        VALKEY_ENDPOINT       = module.valkey_dynamodb["api_4"].valkey_configuration_endpoint
        API4_BACKEND_ENDPOINT = "http://gm-dev-api-4-alb"
        AMP_WORKSPACE_ID      = module.observability_security.amp_workspace_id
        DYNAMODB_AUTH_TABLE   = module.valkey_dynamodb["api_1"].dynamodb_auth_table_name
      }
    }
  }
}

module "compute_ecs" {
  for_each = local.ecs_clusters
  source   = "../../modules/compute-ecs-fargate"

  environment                  = "dev"
  project                      = "gm"
  cluster_name                 = each.value.cluster_name
  vpc_id                       = each.value.vpc_id
  public_subnet_ids            = each.value.public_subnets
  private_subnet_ids           = each.value.private_subnets
  services_config              = each.value.services
  workers_config               = each.value.workers
  container_image_uri          = coalesce(var.container_image, var.stats_container_image)
  environment_variables        = each.value.env_vars
  waf_web_acl_arn              = module.edge_routing.waf_web_acl_arn
  amp_remote_write_endpoint    = module.observability_security.amp_workspace_prometheus_endpoint
  enable_canary_deployment     = var.enable_canary_deployment
  enable_appconfig             = true
  enable_scheduled_scaling     = true
  kms_jwt_es256_key_arn        = module.foundation.kms_jwt_signing_arn
  kms_crypto_shredding_key_arn = module.foundation.kms_crypto_shredding_primary_arn
  dynamodb_auth_table_arn      = module.valkey_dynamodb["api_1"].dynamodb_auth_table_name != "" ? "arn:aws:dynamodb:eu-central-1:${data.aws_caller_identity.current.account_id}:table/${module.valkey_dynamodb["api_1"].dynamodb_auth_table_name}" : ""
}

