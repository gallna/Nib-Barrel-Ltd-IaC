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
