# -----------------------------------------------------------------------------
# Data: current region
# -----------------------------------------------------------------------------
data "aws_caller_identity" "current" {}

locals {
  prefix     = "valkey-${var.environment}-${replace(var.api_key, "_", "-")}"
  sqs_prefix = "sqs-${var.environment}-${replace(var.api_key, "_", "-")}"
}

data "aws_subnet" "first" {
  id = var.subnet_ids[0]
}

# -----------------------------------------------------------------------------
# Security Group & Subnet Group for Valkey
# -----------------------------------------------------------------------------
resource "aws_elasticache_subnet_group" "valkey" {
  name       = "${local.prefix}-subnet-group"
  subnet_ids = var.subnet_ids
}

resource "aws_security_group" "valkey" {
  name_prefix = "${local.prefix}-sg-"
  vpc_id      = data.aws_subnet.first.vpc_id

  ingress {
    from_port   = 6379
    to_port     = 6379
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/8"]
  }
}

# -----------------------------------------------------------------------------
# ElastiCache (Valkey) Replication Group
# -----------------------------------------------------------------------------
resource "aws_elasticache_replication_group" "valkey" {
  replication_group_id       = replace(local.prefix, "_", "-")
  description                = "Valkey Cluster for ${var.api_key}"
  node_type                  = var.valkey_node_type
  port                       = 6379
  engine                     = "valkey"
  engine_version             = "7.2" # Using highest available for Valkey/Redis compatibility if 8 is not yet standard in provider
  parameter_group_name       = "default.valkey7.cluster.on"
  subnet_group_name          = aws_elasticache_subnet_group.valkey.name
  security_group_ids         = [aws_security_group.valkey.id]
  automatic_failover_enabled = true
  multi_az_enabled           = true
  at_rest_encryption_enabled = true
  transit_encryption_enabled = true
  kms_key_id                 = var.kms_key_arn

  num_node_groups         = var.valkey_shards
  replicas_per_node_group = var.valkey_replicas_per_shard

  lifecycle {
    ignore_changes = [port]
  }
}

# -----------------------------------------------------------------------------
# SQS Queues (Write-Behind for /stats)
# -----------------------------------------------------------------------------
resource "aws_sqs_queue" "stats_dlq" {
  name              = "${local.sqs_prefix}-stats-dlq"
  kms_master_key_id = var.kms_key_arn
}

resource "aws_sqs_queue" "stats" {
  name              = "${local.sqs_prefix}-stats"
  kms_master_key_id = var.kms_key_arn

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.stats_dlq.arn
    maxReceiveCount     = 5
  })
}

# -----------------------------------------------------------------------------
# SQS Queues (Reconciliation for /payments)
# -----------------------------------------------------------------------------
resource "aws_sqs_queue" "payments_dlq" {
  name              = "${local.sqs_prefix}-payments-dlq"
  kms_master_key_id = var.kms_key_arn
}

resource "aws_sqs_queue" "payments" {
  name              = "${local.sqs_prefix}-payments"
  kms_master_key_id = var.kms_key_arn

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.payments_dlq.arn
    maxReceiveCount     = 3
  })
}

# -----------------------------------------------------------------------------
# Global Tables & Singleton Resources (Crypto-Shredding, BI, Auth)
# -----------------------------------------------------------------------------
resource "aws_dynamodb_table" "auth_sessions" {
  count        = var.create_auth_global_table ? 1 : 0
  name         = "auth-sessions-${var.environment}"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "SessionId"

  attribute {
    name = "SessionId"
    type = "S"
  }

  ttl {
    attribute_name = "ExpiresAt"
    enabled        = true
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = var.kms_key_arn
  }

  # Hardcoding eu-west-1 for the replica as per docs
  replica {
    region_name = "eu-west-1"
  }
}

resource "aws_dynamodb_table" "player_encryption_keys" {
  count        = var.create_auth_global_table ? 1 : 0
  name         = "player-encryption-keys-${var.environment}"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "PlayerId"

  attribute {
    name = "PlayerId"
    type = "S"
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = var.kms_key_arn
  }

  replica {
    region_name = "eu-west-1"
  }
}

# BI Pipeline: S3 Bucket (Iceberg)
resource "aws_s3_bucket" "bi_lake" {
  count  = var.create_auth_global_table ? 1 : 0
  bucket = "gm-${var.environment}-bi-lake-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_server_side_encryption_configuration" "bi_lake" {
  count  = var.create_auth_global_table ? 1 : 0
  bucket = aws_s3_bucket.bi_lake[0].id

  rule {
    apply_server_side_encryption_by_default {
      kms_master_key_id = var.kms_key_arn
      sse_algorithm     = "aws:kms"
    }
  }
}

# BI Pipeline: IAM Role for Firehose
resource "aws_iam_role" "firehose_role" {
  count = var.create_auth_global_table ? 1 : 0
  name  = "firehose-delivery-role-${var.environment}"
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

resource "aws_iam_role_policy" "firehose_policy" {
  count = var.create_auth_global_table ? 1 : 0
  name  = "firehose-delivery-policy"
  role  = aws_iam_role.firehose_role[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:AbortMultipartUpload",
          "s3:GetBucketLocation",
          "s3:GetObject",
          "s3:ListBucket",
          "s3:ListBucketMultipartUploads",
          "s3:PutObject"
        ]
        Resource = [
          aws_s3_bucket.bi_lake[0].arn,
          "${aws_s3_bucket.bi_lake[0].arn}/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = [var.kms_key_arn]
      }
    ]
  })
}

# BI Pipeline: Kinesis Data Firehose (Delivery to S3)
resource "aws_kinesis_firehose_delivery_stream" "bi_stream" {
  count       = var.create_auth_global_table ? 1 : 0
  name        = "bi-delivery-stream-${var.environment}"
  destination = "extended_s3"

  extended_s3_configuration {
    role_arn   = aws_iam_role.firehose_role[0].arn
    bucket_arn = aws_s3_bucket.bi_lake[0].arn

    # We will just write json to s3 and query with Athena (simulating Iceberg table or standard table)
    prefix              = "data/year=!{timestamp:yyyy}/month=!{timestamp:MM}/day=!{timestamp:dd}/"
    error_output_prefix = "errors/year=!{timestamp:yyyy}/month=!{timestamp:MM}/day=!{timestamp:dd}/!{firehose:error-output-type}/"

    buffering_size     = 128
    buffering_interval = 300
  }
}

# Athena Workgroup
resource "aws_athena_workgroup" "bi_workgroup" {
  count = var.create_auth_global_table ? 1 : 0
  name  = "bi-workgroup-${var.environment}"

  configuration {
    enforce_workgroup_configuration    = true
    publish_cloudwatch_metrics_enabled = true

    result_configuration {
      output_location = "s3://${aws_s3_bucket.bi_lake[0].bucket}/athena-results/"
      encryption_configuration {
        encryption_option = "SSE_KMS"
        kms_key_arn       = var.kms_key_arn
      }
    }
  }
}
