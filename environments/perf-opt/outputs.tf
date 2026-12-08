# ---------------------------------------------------------------------------------------------------------------------
# Outputs for perf-opt Environment
# M3 Backward Compatibility + M4 Full Compute Layer (13 Services in 5 Clusters)
# ---------------------------------------------------------------------------------------------------------------------

# Backward-compatible outputs for Milestone 3 (/stats Thin Slice)
output "stats_slice_alb_dns_names" {
  description = "ALB DNS names for the deployed /stats thin vertical slice clusters (M3 backward compatibility)"
  value       = { for k, v in module.compute_ecs : k => v.alb_dns_name }
}

output "stats_slice_alb_arns" {
  description = "ALB ARNs for the deployed /stats thin vertical slice clusters (M3 backward compatibility)"
  value       = { for k, v in module.compute_ecs : k => v.alb_arn }
}

output "stats_slice_ecs_cluster_arns" {
  description = "ECS cluster ARNs for the deployed /stats thin vertical slice clusters (M3 backward compatibility)"
  value       = { for k, v in module.compute_ecs : k => v.ecs_cluster_arn }
}

output "stats_slice_service_arns" {
  description = "ECS HTTP service ARNs per cluster (M3 backward compatibility)"
  value       = { for k, v in module.compute_ecs : k => v.service_arns }
}

output "stats_slice_worker_arns" {
  description = "ECS worker service ARNs per cluster (M3 backward compatibility)"
  value       = { for k, v in module.compute_ecs : k => v.worker_service_arns }
}

# Milestone 4 Complete Compute Outputs
output "all_alb_dns_names" {
  description = "Public DNS names of Application Load Balancers for all 5 clusters"
  value       = { for k, v in module.compute_ecs : k => v.alb_dns_name }
}

output "all_alb_arns" {
  description = "ARNs of Application Load Balancers for all 5 clusters"
  value       = { for k, v in module.compute_ecs : k => v.alb_arn }
}

output "all_ecs_cluster_arns" {
  description = "ARNs of Amazon ECS clusters (api-1, api-2, api-3, api-4, web)"
  value       = { for k, v in module.compute_ecs : k => v.ecs_cluster_arn }
}

output "all_service_arns" {
  description = "Map of all 13 ECS HTTP service ARNs across 5 clusters"
  value       = { for k, v in module.compute_ecs : k => v.service_arns }
}

output "all_worker_arns" {
  description = "Map of all ECS background worker service ARNs across clusters"
  value       = { for k, v in module.compute_ecs : k => v.worker_service_arns }
}

output "appconfig_application_ids" {
  description = "Map of AWS AppConfig LiveOps Application IDs per cluster"
  value       = { for k, v in module.compute_ecs : k => v.appconfig_application_id }
}

output "codedeploy_app_names" {
  description = "Map of AWS CodeDeploy application names per cluster"
  value       = { for k, v in module.compute_ecs : k => v.codedeploy_app_name }
}

output "kms_jwt_signing_arn" {
  description = "Asymmetric KMS key ARN for ES256 JWT signing and verification"
  value       = module.foundation.kms_jwt_signing_arn
}

output "kms_crypto_shredding_primary_arn" {
  description = "Multi-Region KMS Crypto-Shredding primary key ARN (eu-central-1)"
  value       = module.foundation.kms_crypto_shredding_primary_arn
}

# Data Layer Outputs
output "valkey_endpoints" {
  description = "Configuration endpoints for ElastiCache Valkey clusters"
  value       = { for k, v in module.valkey_dynamodb : k => v.valkey_configuration_endpoint }
}

output "aurora_rds_proxy_rw_endpoints" {
  description = "Primary RDS Proxy Read/Write endpoints for Aurora clusters"
  value       = { for k, v in module.aurora_global : k => v.primary_rds_proxy_rw_endpoint }
}

output "stats_sqs_queue_urls" {
  description = "SQS Queue URLs for /stats Write-Behind buffering"
  value       = { for k, v in module.valkey_dynamodb : k => v.stats_sqs_queue_url }
}

output "payments_reconciliation_queue_urls" {
  description = "SQS Queue URLs for /payments 3rd-party reconciliation"
  value       = { for k, v in module.valkey_dynamodb : k => v.payments_reconciliation_queue_url }
}

output "dynamodb_auth_table_name" {
  description = "DynamoDB Global Table name for stateless auth sessions"
  value       = module.valkey_dynamodb["api_1"].dynamodb_auth_table_name
}
