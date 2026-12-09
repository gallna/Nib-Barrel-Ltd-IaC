output "organization_id" {
  description = "AWS Organization ID"
  value       = var.create_organization ? aws_organizations_organization.org[0].id : null
}

output "organization_arn" {
  description = "AWS Organization ARN"
  value       = var.create_organization ? aws_organizations_organization.org[0].arn : null
}

output "gaming_ou_id" {
  description = "Gaming Workloads Organizational Unit ID"
  value       = var.create_organization ? aws_organizations_organizational_unit.gaming_ou[0].id : null
}

output "account_ids" {
  description = "Map of AWS Account logical names to AWS Account IDs"
  value = var.create_organization ? merge(
    { for k, v in aws_organizations_account.accounts : k => v.id },
    { for k, v in aws_organizations_account.security_accounts : k => v.id }
  ) : {}
}

output "security_ou_id" {
  description = "Security Organizational Unit ID"
  value       = var.create_organization ? aws_organizations_organizational_unit.security_ou[0].id : null
}

output "log_archive_account_id" {
  description = "AWS Account ID for dedicated log-archive audit vault"
  value       = var.create_organization ? try(aws_organizations_account.security_accounts["log-archive"].id, null) : null
}

output "security_tooling_account_id" {
  description = "AWS Account ID for dedicated security-tooling SOC/SRE account"
  value       = var.create_organization ? try(aws_organizations_account.security_accounts["security-tooling"].id, null) : null
}

output "audit_guardrails_policy_id" {
  description = "Service Control Policy ID for Security & Audit Guardrails"
  value       = var.create_organization ? aws_organizations_policy.audit_guardrails[0].id : null
}

output "cloudtrail_kms_arn" {
  description = "Dedicated KMS CMK ARN for central audit log encryption"
  value       = var.enable_audit_logging ? aws_kms_key.cloudtrail_kms[0].arn : null
}

output "cloudtrail_kms_alias" {
  description = "Dedicated KMS CMK alias for central audit log encryption"
  value       = var.enable_audit_logging ? aws_kms_alias.cloudtrail_kms_alias[0].name : null
}

output "log_archive_bucket_id" {
  description = "Central WORM S3 Log Archive bucket ID with Object Lock compliance retention"
  value       = var.enable_audit_logging ? aws_s3_bucket.log_archive[0].id : null
}

output "log_archive_bucket_arn" {
  description = "Central WORM S3 Log Archive bucket ARN with Object Lock compliance retention"
  value       = var.enable_audit_logging ? aws_s3_bucket.log_archive[0].arn : null
}

output "organization_trail_arn" {
  description = "Organizational Multi-Region AWS CloudTrail ARN"
  value       = var.enable_audit_logging ? aws_cloudtrail.organization_trail[0].arn : null
}

output "organization_trail_name" {
  description = "Organizational Multi-Region AWS CloudTrail name"
  value       = var.enable_audit_logging ? aws_cloudtrail.organization_trail[0].name : null
}

output "cicd_role_arn" {
  description = "IAM Role ARN for CI/CD GitHub Actions OIDC"
  value       = aws_iam_role.ci_cd_oidc.arn
}

output "kms_general_primary_arn" {
  description = "Multi-Region KMS general platform primary key ARN (eu-central-1)"
  value       = aws_kms_key.multiregion_general.arn
}

output "kms_general_primary_alias" {
  description = "Multi-Region KMS general platform primary key alias (eu-central-1)"
  value       = aws_kms_alias.multiregion_general_alias.name
}

output "kms_general_dr_arn" {
  description = "Multi-Region KMS general platform replica key ARN (eu-west-1)"
  value       = try(aws_kms_replica_key.multiregion_general_dr[0].arn, aws_kms_key.multiregion_general.arn)
}

output "kms_general_dr_alias" {
  description = "Multi-Region KMS general platform replica key alias (eu-west-1)"
  value       = try(aws_kms_alias.multiregion_general_dr_alias[0].name, aws_kms_alias.multiregion_general_alias.name)
}

output "kms_crypto_shredding_primary_arn" {
  description = "Multi-Region KMS Crypto-Shredding primary key ARN (eu-central-1)"
  value       = aws_kms_key.crypto_shredding.arn
}

output "kms_crypto_shredding_primary_alias" {
  description = "Multi-Region KMS Crypto-Shredding primary key alias (eu-central-1)"
  value       = aws_kms_alias.crypto_shredding_alias.name
}

output "kms_crypto_shredding_dr_arn" {
  description = "Multi-Region KMS Crypto-Shredding replica key ARN (eu-west-1)"
  value       = try(aws_kms_replica_key.crypto_shredding_dr[0].arn, aws_kms_key.crypto_shredding.arn)
}

output "kms_crypto_shredding_dr_alias" {
  description = "Multi-Region KMS Crypto-Shredding replica key alias (eu-west-1)"
  value       = try(aws_kms_alias.crypto_shredding_dr_alias[0].name, aws_kms_alias.crypto_shredding_alias.name)
}

output "kms_jwt_signing_arn" {
  description = "Asymmetric KMS key ARN for ES256 JWT signing and verification"
  value       = aws_kms_key.jwt_signing.arn
}

output "kms_jwt_signing_alias" {
  description = "Asymmetric KMS key alias for ES256 JWT signing and verification"
  value       = aws_kms_alias.jwt_signing_alias.name
}
