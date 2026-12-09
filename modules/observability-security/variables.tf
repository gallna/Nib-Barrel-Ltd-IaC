variable "environment" {
  type        = string
  description = "Target environment name"
}

variable "project" {
  type        = string
  description = "Project prefix identifier"
  default     = "gm"
}

variable "pagerduty_sns_topic_arn" {
  type        = string
  description = "PagerDuty SNS topic ARN for SEV-1 incident paging"
  default     = ""
}

variable "enable_chaos_experiments" {
  type        = bool
  description = "Whether to provision AWS FIS Chaos Engineering experiment templates"
  default     = false
}

variable "enable_compliance_framework" {
  type        = bool
  description = "Enable AWS Config recorder, ISO/IEC 27001 Conformance Pack, and Security Hub compliance framework"
  default     = true
}
