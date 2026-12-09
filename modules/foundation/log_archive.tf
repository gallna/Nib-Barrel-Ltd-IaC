# ---------------------------------------------------------------------------------------------------------------------
# Centralized WORM Log Archive & Organizational CloudTrail (Milestone 6 / ADR-012)
# ---------------------------------------------------------------------------------------------------------------------

# 1. Dedicated KMS CMK for Audit Log Encryption (CloudTrail, S3 Object Lock, CloudWatch Logs)
data "aws_iam_policy_document" "cloudtrail_kms_policy" {
  count = var.enable_audit_logging ? 1 : 0

  #checkov:skip=CKV_AWS_111: KMS key policy requires Resource * to delegate administration to account IAM
  #checkov:skip=CKV_AWS_109: KMS key policy requires Resource * to delegate administration to account IAM
  #checkov:skip=CKV_AWS_356: KMS key policy requires Resource * to delegate administration to account IAM
  statement {
    sid    = "EnableIAMUserPermissions"
    effect = "Allow"
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
    actions   = ["kms:*"]
    resources = ["*"]
  }

  statement {
    sid    = "AllowCloudTrailEncrypt"
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    actions = [
      "kms:GenerateDataKey*",
      "kms:DescribeKey"
    ]
    resources = ["*"]
    condition {
      test     = "StringLike"
      variable = "kms:EncryptionContext:aws:cloudtrail:arn"
      values = [
        "arn:aws:cloudtrail:*:${data.aws_caller_identity.current.account_id}:trail/*",
        "arn:aws:cloudtrail:*:*:trail/*"
      ]
    }
  }

  statement {
    sid    = "AllowCloudTrailDecrypt"
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    actions = [
      "kms:Decrypt"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "AllowCloudWatchLogs"
    effect = "Allow"
    principals {
      type = "Service"
      identifiers = [
        "logs.${data.aws_region.current.region}.amazonaws.com",
        "logs.amazonaws.com"
      ]
    }
    actions = [
      "kms:Encrypt*",
      "kms:Decrypt*",
      "kms:ReEncrypt*",
      "kms:GenerateDataKey*",
      "kms:Describe*"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "AllowConfigService"
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    actions = [
      "kms:GenerateDataKey*",
      "kms:Decrypt*",
      "kms:Encrypt*",
      "kms:DescribeKey"
    ]
    resources = ["*"]
  }
}

resource "aws_kms_key" "cloudtrail_kms" {
  count                   = var.enable_audit_logging ? 1 : 0
  description             = "Dedicated KMS CMK for centralized WORM audit log encryption (CloudTrail, Config) in ${var.environment}"
  deletion_window_in_days = 30
  enable_key_rotation     = true
  policy                  = data.aws_iam_policy_document.cloudtrail_kms_policy[0].json

  tags = {
    Name               = "${var.project}-${var.environment}-cloudtrail-kms"
    Environment        = var.environment
    ServiceDomain      = "platform"
    ServicePath        = "shared"
    OwnerSquad         = "observability-sre"
    DataClassification = "confidential"
    BackupTier         = "critical-dr"
    ManagedBy          = "opentofu"
    StateLayer         = "00-foundation"
    ComplianceScope    = "iso27001"
  }
}

resource "aws_kms_alias" "cloudtrail_kms_alias" {
  count         = var.enable_audit_logging ? 1 : 0
  name          = "alias/${var.project}-${var.environment}-cloudtrail-audit"
  target_key_id = aws_kms_key.cloudtrail_kms[0].key_id
}

# 2. Central S3 Bucket for WORM Log Archive (Object Lock Compliance Mode 365 Days)
resource "aws_s3_bucket" "log_archive" {
  count = var.enable_audit_logging ? 1 : 0

  #checkov:skip=CKV_AWS_18: Central WORM audit log archive bucket does not require self-access logging
  #checkov:skip=CKV_AWS_144: Cross-region replication not required for audit bucket (Object Lock compliance retention enforced)
  #checkov:skip=CKV2_AWS_62: Event notifications not required for audit log archive bucket
  bucket        = "${var.project}-${var.environment}-log-archive-${data.aws_caller_identity.current.account_id}"
  force_destroy = false

  object_lock_enabled = true

  tags = {
    Name               = "${var.project}-${var.environment}-log-archive"
    Environment        = var.environment
    ServiceDomain      = "platform"
    ServicePath        = "shared"
    OwnerSquad         = "observability-sre"
    DataClassification = "confidential"
    BackupTier         = "critical-dr"
    ManagedBy          = "opentofu"
    StateLayer         = "00-foundation"
    ComplianceScope    = "iso27001"
  }
}

resource "aws_s3_bucket_versioning" "log_archive" {
  count  = var.enable_audit_logging ? 1 : 0
  bucket = aws_s3_bucket.log_archive[0].id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_object_lock_configuration" "log_archive" {
  count  = var.enable_audit_logging ? 1 : 0
  bucket = aws_s3_bucket.log_archive[0].id

  rule {
    default_retention {
      mode = "COMPLIANCE"
      days = 365
    }
  }

  depends_on = [aws_s3_bucket_versioning.log_archive]
}

resource "aws_s3_bucket_server_side_encryption_configuration" "log_archive" {
  count  = var.enable_audit_logging ? 1 : 0
  bucket = aws_s3_bucket.log_archive[0].id

  rule {
    apply_server_side_encryption_by_default {
      kms_master_key_id = aws_kms_key.cloudtrail_kms[0].arn
      sse_algorithm     = "aws:kms"
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "log_archive" {
  count  = var.enable_audit_logging ? 1 : 0
  bucket = aws_s3_bucket.log_archive[0].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "log_archive" {
  count  = var.enable_audit_logging ? 1 : 0
  bucket = aws_s3_bucket.log_archive[0].id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "log_archive" {
  count  = var.enable_audit_logging ? 1 : 0
  bucket = aws_s3_bucket.log_archive[0].id

  rule {
    id     = "audit-logs-lifecycle"
    status = "Enabled"

    transition {
      days          = 90
      storage_class = "GLACIER"
    }

    expiration {
      days = 730
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

data "aws_iam_policy_document" "log_archive_bucket_policy" {
  count = var.enable_audit_logging ? 1 : 0

  statement {
    sid    = "EnforceTLSRequestsOnly"
    effect = "Deny"
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.log_archive[0].arn,
      "${aws_s3_bucket.log_archive[0].arn}/*"
    ]
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  statement {
    sid    = "AWSCloudTrailAclCheck"
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    actions   = ["s3:GetBucketAcl"]
    resources = [aws_s3_bucket.log_archive[0].arn]
  }

  statement {
    sid    = "AWSCloudTrailWrite"
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    actions = ["s3:PutObject"]
    resources = [
      "${aws_s3_bucket.log_archive[0].arn}/AWSLogs/*"
    ]
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
  }

  statement {
    sid    = "AWSConfigBucketPermissionsCheck"
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    actions   = ["s3:GetBucketAcl"]
    resources = [aws_s3_bucket.log_archive[0].arn]
  }

  statement {
    sid    = "AWSConfigBucketDelivery"
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    actions = ["s3:PutObject"]
    resources = [
      "${aws_s3_bucket.log_archive[0].arn}/AWSLogs/*"
    ]
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
  }
}

resource "aws_s3_bucket_policy" "log_archive" {
  count  = var.enable_audit_logging ? 1 : 0
  bucket = aws_s3_bucket.log_archive[0].id
  policy = data.aws_iam_policy_document.log_archive_bucket_policy[0].json
}

# 3. CloudWatch Log Group & IAM Role for CloudTrail
resource "aws_cloudwatch_log_group" "cloudtrail_audit" {
  count             = var.enable_audit_logging ? 1 : 0
  name              = "/aws/cloudtrail/${var.project}-${var.environment}-audit"
  retention_in_days = 365
  kms_key_id        = aws_kms_key.cloudtrail_kms[0].arn

  tags = {
    Name               = "${var.project}-${var.environment}-cloudtrail-logs"
    Environment        = var.environment
    ServiceDomain      = "platform"
    ServicePath        = "shared"
    OwnerSquad         = "observability-sre"
    DataClassification = "confidential"
    BackupTier         = "critical-dr"
    ManagedBy          = "opentofu"
    StateLayer         = "00-foundation"
    ComplianceScope    = "iso27001"
  }
}

resource "aws_iam_role" "cloudtrail_cloudwatch_role" {
  count = var.enable_audit_logging ? 1 : 0
  name  = "${var.project}-${var.environment}-cloudtrail-cw-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "cloudtrail.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Environment        = var.environment
    ServiceDomain      = "platform"
    ServicePath        = "shared"
    OwnerSquad         = "observability-sre"
    DataClassification = "confidential"
    BackupTier         = "critical-dr"
    ManagedBy          = "opentofu"
    StateLayer         = "00-foundation"
    ComplianceScope    = "iso27001"
  }
}

resource "aws_iam_role_policy" "cloudtrail_cloudwatch_policy" {
  count = var.enable_audit_logging ? 1 : 0
  name  = "${var.project}-${var.environment}-cloudtrail-cw-policy"
  role  = aws_iam_role.cloudtrail_cloudwatch_role[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "${aws_cloudwatch_log_group.cloudtrail_audit[0].arn}:*"
      }
    ]
  })
}

# 4. Multi-Region Organizational AWS CloudTrail
resource "aws_cloudtrail" "organization_trail" {
  #checkov:skip=CKV_AWS_252: CloudTrail integrated with CloudWatch Logs and S3 WORM archive; SNS delivery topic not required for organizational trail
  count                         = var.enable_audit_logging ? 1 : 0
  name                          = "${var.project}-${var.environment}-audit-trail"
  s3_bucket_name                = aws_s3_bucket.log_archive[0].id
  include_global_service_events = true
  is_multi_region_trail         = true
  is_organization_trail         = var.create_organization
  enable_log_file_validation    = true
  kms_key_id                    = aws_kms_key.cloudtrail_kms[0].arn

  cloud_watch_logs_group_arn = "${aws_cloudwatch_log_group.cloudtrail_audit[0].arn}:*"
  cloud_watch_logs_role_arn  = aws_iam_role.cloudtrail_cloudwatch_role[0].arn

  tags = {
    Name               = "${var.project}-${var.environment}-audit-trail"
    Environment        = var.environment
    ServiceDomain      = "platform"
    ServicePath        = "shared"
    OwnerSquad         = "observability-sre"
    DataClassification = "confidential"
    BackupTier         = "critical-dr"
    ManagedBy          = "opentofu"
    StateLayer         = "00-foundation"
    ComplianceScope    = "iso27001"
  }

  depends_on = [
    aws_s3_bucket_policy.log_archive
  ]
}
