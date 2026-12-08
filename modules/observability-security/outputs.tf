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
