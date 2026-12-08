output "global_cluster_id" {
  description = "The ID of the Aurora Global Cluster"
  value       = aws_rds_global_cluster.global.id
}

output "primary_rds_proxy_rw_endpoint" {
  description = "Primary RDS Proxy Read/Write endpoint"
  value       = aws_db_proxy.primary.endpoint
}

output "primary_rds_proxy_ro_endpoint" {
  description = "Primary RDS Proxy Read-Only endpoint"
  value       = aws_db_proxy_endpoint.primary_ro.endpoint
}

output "dr_rds_proxy_rw_endpoint" {
  description = "DR RDS Proxy Read/Write endpoint"
  value       = aws_db_proxy.dr.endpoint
}

output "dr_rds_proxy_ro_endpoint" {
  description = "DR RDS Proxy Read-Only endpoint"
  value       = aws_db_proxy_endpoint.dr_ro.endpoint
}

output "db_secret_arn" {
  description = "ARN of the Secrets Manager secret for DB credentials"
  value       = aws_secretsmanager_secret.db_credentials.arn
}

output "db_security_group_id" {
  description = "Security Group ID for the primary DB"
  value       = aws_security_group.primary_db.id
}
