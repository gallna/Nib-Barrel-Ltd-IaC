output "valkey_configuration_endpoint" {
  description = "Valkey cluster configuration endpoint"
  value       = aws_elasticache_replication_group.valkey.configuration_endpoint_address
}

output "valkey_security_group_id" {
  description = "Valkey security group ID"
  value       = aws_security_group.valkey.id
}

output "stats_sqs_queue_url" {
  description = "URL of the /stats Write-Behind SQS queue"
  value       = aws_sqs_queue.stats.url
}

output "stats_sqs_queue_arn" {
  description = "ARN of the /stats Write-Behind SQS queue"
  value       = aws_sqs_queue.stats.arn
}

output "payments_reconciliation_queue_url" {
  description = "URL of the /payments reconciliation SQS queue"
  value       = aws_sqs_queue.payments.url
}

output "payments_reconciliation_queue_arn" {
  description = "ARN of the /payments reconciliation SQS queue"
  value       = aws_sqs_queue.payments.arn
}

output "dynamodb_auth_table_name" {
  description = "Name of the DynamoDB Auth sessions table"
  value       = var.create_auth_global_table ? aws_dynamodb_table.auth_sessions[0].name : ""
}
