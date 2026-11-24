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