output "ecs_cluster_arn" {
  description = "ARN of the Amazon ECS cluster"
  value       = aws_ecs_cluster.main.arn
}

output "ecs_cluster_name" {
  description = "Name of the Amazon ECS cluster"
  value       = aws_ecs_cluster.main.name
}

output "alb_arn" {
  description = "ARN of the Application Load Balancer"
  value       = aws_lb.main.arn
}

output "alb_dns_name" {
  description = "Public DNS name of the Application Load Balancer"
  value       = aws_lb.main.dns_name
}

output "alb_zone_id" {
  description = "Canonical hosted zone ID of the Application Load Balancer"
  value       = aws_lb.main.zone_id
}

output "alb_arn_suffix" {
  description = "ARN suffix of the Application Load Balancer"
  value       = aws_lb.main.arn_suffix
}

output "alb_security_group_id" {
  description = "Security Group ID of the Application Load Balancer"
  value       = aws_security_group.alb.id
}

output "ecs_tasks_security_group_id" {
  description = "Security Group ID for ECS Fargate tasks"
  value       = aws_security_group.ecs_tasks.id
}

output "service_arns" {
  description = "Map of ECS service names to their ARNs"
  value       = { for k, v in aws_ecs_service.services : k => v.id }
}

output "worker_service_arns" {
  description = "Map of ECS worker service names to their ARNs"
  value       = { for k, v in aws_ecs_service.workers : k => v.id }
}

output "target_group_arns" {
  description = "Map of service names to ALB target group ARNs"
  value       = { for k, v in aws_lb_target_group.services : k => v.arn }
}

output "task_execution_role_arn" {
  description = "IAM Role ARN for ECS Task Execution"
  value       = aws_iam_role.execution_role.arn
}

output "task_role_arn" {
  description = "IAM Role ARN for ECS Tasks"
  value       = aws_iam_role.task_role.arn
}
