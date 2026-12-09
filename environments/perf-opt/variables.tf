variable "dr_region" {
  description = "Region DR (domyślnie eu-west-1; nadpisywany w emulator.auto.tfvars dla lokalnego emulatora)."
  type        = string
  default     = "eu-west-1"
}

variable "dr_availability_zones" {
  description = "Strefy AZ dla regionu DR."
  type        = list(string)
  default     = ["eu-west-1a", "eu-west-1b", "eu-west-1c"]
}
variable "enable_service_quotas" {
  description = "Zarządzanie limitami AWS Service Quotas (wyłączyć dla lokalnych emulatorów AWS)."
  type        = bool
  default     = true
}
variable "enable_dr_replicas" {
  description = "Tworzenie replik Multi-Region KMS (wyłączyć, gdy emulator działa w pojedynczym regionie)."
  type        = bool
  default     = true
}

variable "manage_default_security_group" {
  description = "Zarządzanie domyślną grupą bezpieczeństwa VPC (wyłączyć dla lokalnego emulatora)."
  type        = bool
  default     = true
}

variable "stats_container_image" {
  description = "URI obrazu kontenera dla serwisu /stats oraz workera batch upsert."
  type        = string
  default     = "public.ecr.aws/ecs-sample-image/amazon-ecs-sample:latest"
}

variable "container_image" {
  description = "URI obrazu kontenera dla 13 serwisów ECS oraz workerów."
  type        = string
  default     = "public.ecr.aws/ecs-sample-image/amazon-ecs-sample:latest"
}

variable "enable_canary_deployment" {
  description = "Włączenie wdrożeń Canary przez AWS CodeDeploy."
  type        = bool
  default     = false
}

variable "enable_compliance_framework" {
  description = "Włączenie AWS Config Conformance Pack i Security Hub dla ciągłej zgodności ISO 27001 (wyłączane na emulatorze)."
  type        = bool
  default     = false
}
