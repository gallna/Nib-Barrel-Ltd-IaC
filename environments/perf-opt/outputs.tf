output "stats_slice_alb_dns_names" {
  description = "ALB DNS names for the deployed /stats thin vertical slice clusters"
  value       = { for k, v in module.compute_ecs_stats_slice : k => v.alb_dns_name }
}

output "stats_slice_alb_arns" {
  description = "ALB ARNs for the deployed /stats thin vertical slice clusters"
  value       = { for k, v in module.compute_ecs_stats_slice : k => v.alb_arn }
}

output "stats_slice_ecs_cluster_arns" {
  description = "ECS cluster ARNs for the deployed /stats thin vertical slice clusters"
  value       = { for k, v in module.compute_ecs_stats_slice : k => v.ecs_cluster_arn }
}

output "stats_slice_service_arns" {
  description = "ECS HTTP service ARNs per cluster"
  value       = { for k, v in module.compute_ecs_stats_slice : k => v.service_arns }
}

output "stats_slice_worker_arns" {
  description = "ECS worker service ARNs per cluster"
  value       = { for k, v in module.compute_ecs_stats_slice : k => v.worker_service_arns }
}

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
