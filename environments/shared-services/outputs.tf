# ---------------------------------------------------------------------------------------------------------------------
# Outputs for shared-services Environment
# ---------------------------------------------------------------------------------------------------------------------

output "kms_jwt_signing_arn" {
  description = "Asymmetric KMS key ARN for ES256 JWT signing and verification"
  value       = module.foundation.kms_jwt_signing_arn
}

output "kms_crypto_shredding_primary_arn" {
  description = "Multi-Region KMS Crypto-Shredding primary key ARN (eu-central-1)"
  value       = module.foundation.kms_crypto_shredding_primary_arn
}

output "kms_general_primary_arn" {
  description = "General KMS primary key ARN (eu-central-1)"
  value       = module.foundation.kms_general_primary_arn
}

output "amp_workspace_id" {
  description = "Amazon Managed Prometheus Workspace ID"
  value       = module.observability_security.amp_workspace_id
}

output "amp_workspace_prometheus_endpoint" {
  description = "Amazon Managed Prometheus Workspace Prometheus Endpoint"
  value       = module.observability_security.amp_workspace_prometheus_endpoint
}

# Milestone 6 Outputs: Governance & Security
output "organization_id" {
  description = "AWS Organization ID"
  value       = module.foundation.organization_id
}

output "security_ou_id" {
  description = "Security Organizational Unit ID"
  value       = module.foundation.security_ou_id
}

output "log_archive_account_id" {
  description = "Log Archive AWS Account ID"
  value       = module.foundation.log_archive_account_id
}

output "security_tooling_account_id" {
  description = "Security Tooling AWS Account ID"
  value       = module.foundation.security_tooling_account_id
}

output "audit_guardrails_policy_id" {
  description = "Audit guardrails SCP policy ID"
  value       = module.foundation.audit_guardrails_policy_id
}

output "log_archive_bucket_id" {
  description = "Central WORM S3 Log Archive bucket ID"
  value       = module.foundation.log_archive_bucket_id
}

output "log_archive_bucket_arn" {
  description = "Central WORM S3 Log Archive bucket ARN"
  value       = module.foundation.log_archive_bucket_arn
}

output "cloudtrail_kms_arn" {
  description = "Dedicated KMS CMK ARN for central audit log encryption"
  value       = module.foundation.cloudtrail_kms_arn
}

output "organization_trail_arn" {
  description = "Organizational Multi-Region AWS CloudTrail ARN"
  value       = module.foundation.organization_trail_arn
}

output "securityhub_account_id" {
  description = "Security Hub account ID"
  value       = module.observability_security.securityhub_account_id
}

output "config_recorder_id" {
  description = "AWS Config configuration recorder ID"
  value       = module.observability_security.config_recorder_id
}
