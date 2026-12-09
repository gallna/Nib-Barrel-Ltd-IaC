variable "create_organization" {
  description = "Tworzenie AWS Organizations, OUs, kont i guardrails SCP."
  type        = bool
  default     = true
}

variable "enable_audit_logging" {
  description = "Tworzenie centralnego archiwum logów S3 WORM i organizacyjnego CloudTrail."
  type        = bool
  default     = true
}

variable "enable_compliance_framework" {
  description = "Włączenie AWS Config Conformance Pack i Security Hub."
  type        = bool
  default     = false
}
