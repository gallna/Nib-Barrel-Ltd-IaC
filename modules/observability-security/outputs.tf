output "amp_workspace_id" {
  description = "Amazon Managed Prometheus workspace ID"
  value       = aws_prometheus_workspace.main.id
}

output "amp_workspace_arn" {
  description = "Amazon Managed Prometheus workspace ARN"
  value       = aws_prometheus_workspace.main.arn
}

output "amp_workspace_prometheus_endpoint" {
  description = "Amazon Managed Prometheus workspace remote write prometheus endpoint"
  value       = aws_prometheus_workspace.main.prometheus_endpoint
}

output "grafana_workspace_id" {
  description = "Amazon Managed Grafana workspace ID"
  value       = aws_grafana_workspace.main.id
}

output "grafana_workspace_endpoint" {
  description = "Amazon Managed Grafana workspace endpoint"
  value       = aws_grafana_workspace.main.endpoint
}

output "alerts_sns_topic_arn" {
  description = "SNS topic ARN for operational alerts"
  value       = aws_sns_topic.alerts.arn
}

output "securityhub_account_id" {
  description = "AWS Security Hub account identifier"
  value       = var.enable_compliance_framework ? aws_securityhub_account.main[0].id : null
}

output "config_recorder_id" {
  description = "AWS Config configuration recorder identifier"
  value       = var.enable_compliance_framework ? aws_config_configuration_recorder.main[0].id : null
}

output "config_conformance_pack_arn" {
  description = "AWS Config ISO/IEC 27001 Conformance Pack ARN"
  value       = var.enable_compliance_framework ? aws_config_conformance_pack.iso_27001[0].arn : null
}

output "config_bucket_arn" {
  description = "S3 bucket ARN for AWS Config snapshots and evaluation delivery"
  value       = var.enable_compliance_framework ? aws_s3_bucket.config_bucket[0].arn : null
}
