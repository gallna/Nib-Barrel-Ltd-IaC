# ---------------------------------------------------------------------------------------------------------------------
# Continuous Compliance: AWS Config, ISO 27001 Conformance Pack & AWS Security Hub (M6 / ADR-012)
# ---------------------------------------------------------------------------------------------------------------------

data "aws_region" "current" {}

# 1. IAM Role for AWS Config
resource "aws_iam_role" "config_role" {
  count = var.enable_compliance_framework ? 1 : 0
  name  = "${var.project}-${var.environment}-aws-config-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "config.amazonaws.com"
        }
      }
    ]
  })

  tags = {
    Environment        = var.environment
    ServiceDomain      = "platform"
    ServicePath        = "shared"
    OwnerSquad         = "observability-sre"
    DataClassification = "confidential"
    BackupTier         = "standard"
    ManagedBy          = "opentofu"
    StateLayer         = "03-compute-apps"
    ComplianceScope    = "iso27001"
  }
}

resource "aws_iam_role_policy_attachment" "config_role_attachment" {
  count      = var.enable_compliance_framework ? 1 : 0
  role       = aws_iam_role.config_role[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWS_ConfigRole"
}

# 2. S3 Bucket for AWS Config Snapshots and Delivery Channel
resource "aws_s3_bucket" "config_bucket" {
  count = var.enable_compliance_framework ? 1 : 0

  #checkov:skip=CKV_AWS_18: AWS Config delivery bucket does not require self-access logging
  #checkov:skip=CKV_AWS_144: Cross-region replication not required for config snapshots
  #checkov:skip=CKV2_AWS_62: Event notifications not required for config bucket
  bucket        = "${var.project}-${var.environment}-config-${data.aws_caller_identity.current.account_id}"
  force_destroy = true

  tags = {
    Name               = "${var.project}-${var.environment}-config"
    Environment        = var.environment
    ServiceDomain      = "platform"
    ServicePath        = "shared"
    OwnerSquad         = "observability-sre"
    DataClassification = "confidential"
    BackupTier         = "standard"
    ManagedBy          = "opentofu"
    StateLayer         = "03-compute-apps"
    ComplianceScope    = "iso27001"
  }
}

resource "aws_s3_bucket_versioning" "config_bucket" {
  count  = var.enable_compliance_framework ? 1 : 0
  bucket = aws_s3_bucket.config_bucket[0].id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "config_bucket" {
  count  = var.enable_compliance_framework ? 1 : 0
  bucket = aws_s3_bucket.config_bucket[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "config_bucket" {
  count  = var.enable_compliance_framework ? 1 : 0
  bucket = aws_s3_bucket.config_bucket[0].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "config_bucket" {
  count  = var.enable_compliance_framework ? 1 : 0
  bucket = aws_s3_bucket.config_bucket[0].id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "config_bucket" {
  count  = var.enable_compliance_framework ? 1 : 0
  bucket = aws_s3_bucket.config_bucket[0].id

  rule {
    id     = "config-snapshots-lifecycle"
    status = "Enabled"

    expiration {
      days = 365
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

data "aws_iam_policy_document" "config_bucket_policy" {
  count = var.enable_compliance_framework ? 1 : 0

  statement {
    sid    = "EnforceTLSRequestsOnly"
    effect = "Deny"
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.config_bucket[0].arn,
      "${aws_s3_bucket.config_bucket[0].arn}/*"
    ]
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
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
    resources = [aws_s3_bucket.config_bucket[0].arn]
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
      "${aws_s3_bucket.config_bucket[0].arn}/AWSLogs/*"
    ]
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
  }
}

resource "aws_s3_bucket_policy" "config_bucket" {
  count  = var.enable_compliance_framework ? 1 : 0
  bucket = aws_s3_bucket.config_bucket[0].id
  policy = data.aws_iam_policy_document.config_bucket_policy[0].json
}

# 3. AWS Config Recorder & Delivery Channel
resource "aws_config_configuration_recorder" "main" {
  count    = var.enable_compliance_framework ? 1 : 0
  name     = "${var.project}-${var.environment}-recorder"
  role_arn = aws_iam_role.config_role[0].arn

  recording_group {
    all_supported                 = true
    include_global_resource_types = true
  }
}

resource "aws_config_delivery_channel" "main" {
  count          = var.enable_compliance_framework ? 1 : 0
  name           = "${var.project}-${var.environment}-delivery-channel"
  s3_bucket_name = aws_s3_bucket.config_bucket[0].id

  snapshot_delivery_properties {
    delivery_frequency = "TwentyFour_Hours"
  }

  depends_on = [aws_config_configuration_recorder.main]
}

resource "aws_config_configuration_recorder_status" "main" {
  count      = var.enable_compliance_framework ? 1 : 0
  name       = aws_config_configuration_recorder.main[0].name
  is_enabled = true

  depends_on = [
    aws_config_delivery_channel.main,
    aws_s3_bucket_policy.config_bucket
  ]
}

# 4. AWS Config Conformance Pack for ISO/IEC 27001:2022
resource "aws_config_conformance_pack" "iso_27001" {
  count = var.enable_compliance_framework ? 1 : 0
  name  = "${var.project}-${var.environment}-iso-27001-2022"

  template_body = <<-YAML
Parameters: {}
Resources:
  AccountPartofOrganizations:
    Properties:
      ConfigRuleName: AccountPartofOrganizations
      Source:
        Owner: AWS
        SourceIdentifier: ACCOUNT_PART_OF_ORGANIZATIONS
    Type: AWS::Config::ConfigRule
  CloudTrailEnabled:
    Properties:
      ConfigRuleName: CloudTrailEnabled
      Source:
        Owner: AWS
        SourceIdentifier: CLOUD_TRAIL_ENABLED
    Type: AWS::Config::ConfigRule
  CloudTrailEncryptionEnabled:
    Properties:
      ConfigRuleName: CloudTrailEncryptionEnabled
      Source:
        Owner: AWS
        SourceIdentifier: CLOUD_TRAIL_ENCRYPTION_ENABLED
    Type: AWS::Config::ConfigRule
  CloudTrailLogFileValidationEnabled:
    Properties:
      ConfigRuleName: CloudTrailLogFileValidationEnabled
      Source:
        Owner: AWS
        SourceIdentifier: CLOUD_TRAIL_LOG_FILE_VALIDATION_ENABLED
    Type: AWS::Config::ConfigRule
  S3BucketPublicReadProhibited:
    Properties:
      ConfigRuleName: S3BucketPublicReadProhibited
      Source:
        Owner: AWS
        SourceIdentifier: S3_BUCKET_PUBLIC_READ_PROHIBITED
    Type: AWS::Config::ConfigRule
  S3BucketPublicWriteProhibited:
    Properties:
      ConfigRuleName: S3BucketPublicWriteProhibited
      Source:
        Owner: AWS
        SourceIdentifier: S3_BUCKET_PUBLIC_WRITE_PROHIBITED
    Type: AWS::Config::ConfigRule
  S3BucketServerSideEncryptionEnabled:
    Properties:
      ConfigRuleName: S3BucketServerSideEncryptionEnabled
      Source:
        Owner: AWS
        SourceIdentifier: S3_BUCKET_SERVER_SIDE_ENCRYPTION_ENABLED
    Type: AWS::Config::ConfigRule
  EncryptedVolumes:
    Properties:
      ConfigRuleName: EncryptedVolumes
      Source:
        Owner: AWS
        SourceIdentifier: ENCRYPTED_VOLUMES
    Type: AWS::Config::ConfigRule
  RdsStorageEncrypted:
    Properties:
      ConfigRuleName: RdsStorageEncrypted
      Source:
        Owner: AWS
        SourceIdentifier: RDS_STORAGE_ENCRYPTED
    Type: AWS::Config::ConfigRule
  IamRootAccessKeyCheck:
    Properties:
      ConfigRuleName: IamRootAccessKeyCheck
      Source:
        Owner: AWS
        SourceIdentifier: IAM_ROOT_ACCESS_KEY_CHECK
    Type: AWS::Config::ConfigRule
  RootAccountMfaEnabled:
    Properties:
      ConfigRuleName: RootAccountMfaEnabled
      Source:
        Owner: AWS
        SourceIdentifier: ROOT_ACCOUNT_MFA_ENABLED
    Type: AWS::Config::ConfigRule
  VpcFlowLogsEnabled:
    Properties:
      ConfigRuleName: VpcFlowLogsEnabled
      Source:
        Owner: AWS
        SourceIdentifier: VPC_FLOW_LOGS_ENABLED
    Type: AWS::Config::ConfigRule
  RestrictedIncomingTraffic:
    Properties:
      ConfigRuleName: RestrictedIncomingTraffic
      Source:
        Owner: AWS
        SourceIdentifier: INCOMING_SSH_DISABLED
    Type: AWS::Config::ConfigRule
YAML

  delivery_s3_bucket = aws_s3_bucket.config_bucket[0].id

  depends_on = [
    aws_config_configuration_recorder_status.main,
    aws_config_delivery_channel.main
  ]
}

# 5. AWS Security Hub with Active Compliance Standards
resource "aws_securityhub_account" "main" {
  count                    = var.enable_compliance_framework ? 1 : 0
  enable_default_standards = false
}

resource "aws_securityhub_standards_subscription" "iso_27001" {
  count         = var.enable_compliance_framework ? 1 : 0
  standards_arn = "arn:aws:securityhub:${data.aws_region.current.region}::standards/iso-iec-27001-2022"
  depends_on    = [aws_securityhub_account.main]
}

resource "aws_securityhub_standards_subscription" "cis" {
  count         = var.enable_compliance_framework ? 1 : 0
  standards_arn = "arn:aws:securityhub:${data.aws_region.current.region}::standards/cis-aws-foundations-benchmark/v/1.4.0"
  depends_on    = [aws_securityhub_account.main]
}
