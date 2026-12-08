variable "api_key" {
  type        = string
  description = "Identifier for the API (e.g., api_1, api_4)"
}

variable "valkey_node_type" {
  type        = string
  description = "Valkey node type (e.g., cache.r7g.2xlarge)"
}

variable "valkey_shards" {
  type        = number
  description = "Number of shards for Valkey"
}

variable "valkey_replicas_per_shard" {
  type        = number
  description = "Number of replicas per shard for Valkey"
}

variable "subnet_ids" {
  type        = list(string)
  description = "Subnets for Valkey, SQS, etc."
}

variable "kms_key_arn" {
  type        = string
  description = "Multi-Region KMS Key ARN for encryption"
}

variable "create_auth_global_table" {
  type        = bool
  default     = false
  description = "Whether to create the DynamoDB global table for /auth"
}

variable "environment" {
  type    = string
  default = "perf-opt"
}
