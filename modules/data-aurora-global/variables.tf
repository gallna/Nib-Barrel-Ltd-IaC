variable "api_key" {
  type        = string
  description = "Identifier for the API (e.g., api_1, api_4)"
}

variable "engine" {
  type        = string
  description = "Aurora engine type: aurora-postgresql or aurora-mysql"
}

variable "engine_version" {
  type        = string
  description = "Aurora engine version"
}

variable "primary_instance_class" {
  type        = string
  description = "Instance class for primary writer"
}

variable "reader_instance_class" {
  type        = string
  description = "Instance class for primary readers"
}

variable "reader_count" {
  type        = number
  description = "Number of readers in primary region"
}

variable "dr_instance_class" {
  type        = string
  description = "Instance class for DR reader(s)"
}

variable "primary_subnet_ids" {
  type        = list(string)
  description = "List of subnet IDs for primary DB cluster"
}

variable "dr_subnet_ids" {
  type        = list(string)
  description = "List of subnet IDs for DR DB cluster"
}

variable "kms_key_arn" {
  type        = string
  description = "Multi-Region KMS Key ARN for encryption"
}

variable "environment" {
  type    = string
  default = "perf-opt"
}
