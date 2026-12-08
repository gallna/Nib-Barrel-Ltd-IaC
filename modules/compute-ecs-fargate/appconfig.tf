# ---------------------------------------------------------------------------------------------------------------------
# AWS AppConfig LiveOps & Runtime Load Shedding Layer (Sections 7 & 8)
# Architecture Decisions: ADR-003, ADR-007, ADR-011
# Remote control of game balance, circuit breakers, and Load Shedding without container restarts
# ---------------------------------------------------------------------------------------------------------------------

resource "aws_appconfig_application" "liveops" {
  count       = var.enable_appconfig ? 1 : 0
  name        = "${local.cluster_full_name}-liveops"
  description = "LiveOps dynamic configuration and load shedding engine for ${local.cluster_full_name}"

  tags = merge(local.common_tags, {
    Name = "${local.cluster_full_name}-liveops"
  })
}

resource "aws_appconfig_environment" "liveops" {
  count          = var.enable_appconfig ? 1 : 0
  name           = var.environment
  description    = "Target environment ${var.environment} for ${local.cluster_full_name} runtime parameters"
  application_id = aws_appconfig_application.liveops[0].id

  tags = merge(local.common_tags, {
    Name = "${local.cluster_full_name}-${var.environment}"
  })
}

resource "aws_appconfig_configuration_profile" "runtime_config" {
  count          = var.enable_appconfig ? 1 : 0
  name           = "${local.cluster_full_name}-runtime-config"
  description    = "JSON Configuration Profile for load shedding, game balance, and circuit breaker thresholds"
  application_id = aws_appconfig_application.liveops[0].id
  location_uri   = "hosted"
  type           = "AWS.Freeform"

  validator {
    type = "JSON_SCHEMA"
    content = jsonencode({
      "$schema" = "http://json-schema.org/draft-04/schema#"
      "type"    = "object"
      "properties" = {
        "load_shedding" = {
          "type" = "object"
          "properties" = {
            "enabled"                = { "type" = "boolean" }
            "max_in_flight_requests" = { "type" = "integer", "minimum" = 10, "maximum" = 5000 }
            "shed_status_code"       = { "type" = "integer", "enum" = [429, 503] }
            "retry_after_seconds"    = { "type" = "integer", "minimum" = 1, "maximum" = 300 }
          }
          "required" = ["enabled", "max_in_flight_requests", "shed_status_code"]
        }
        "game_balance" = {
          "type" = "object"
          "properties" = {
            "xp_multiplier"   = { "type" = "number", "minimum" = 0.1, "maximum" = 10.0 }
            "gold_multiplier" = { "type" = "number", "minimum" = 0.1, "maximum" = 10.0 }
            "drop_rate_boost" = { "type" = "boolean" }
          }
          "required" = ["xp_multiplier", "gold_multiplier"]
        }
        "circuit_breakers" = {
          "type" = "object"
          "properties" = {
            "google_play_error_threshold_pct" = { "type" = "number", "minimum" = 1.0, "maximum" = 100.0 }
            "google_play_timeout_sec"         = { "type" = "number", "minimum" = 0.5, "maximum" = 15.0 }
            "reconciliation_delay_sec"        = { "type" = "integer", "minimum" = 1, "maximum" = 3600 }
          }
          "required" = ["google_play_error_threshold_pct", "google_play_timeout_sec", "reconciliation_delay_sec"]
        }
        "dr_mode" = {
          "type" = "object"
          "properties" = {
            "warmup_active" = { "type" = "boolean" }
            "traffic_pct"   = { "type" = "integer", "minimum" = 0, "maximum" = 100 }
          }
          "required" = ["warmup_active", "traffic_pct"]
        }
      }
      "required" = ["load_shedding", "game_balance", "circuit_breakers", "dr_mode"]
    })
  }

  tags = merge(local.common_tags, {
    Name = "${local.cluster_full_name}-runtime-config"
  })
}

resource "aws_appconfig_hosted_configuration_version" "runtime_config" {
  count                    = var.enable_appconfig ? 1 : 0
  application_id           = aws_appconfig_application.liveops[0].id
  configuration_profile_id = aws_appconfig_configuration_profile.runtime_config[0].configuration_profile_id
  content_type             = "application/json"
  description              = "Initial baseline configuration for LiveOps, Load Shedding and Circuit Breakers"

  content = jsonencode({
    load_shedding = {
      enabled                = true
      max_in_flight_requests = 500
      shed_status_code       = 429
      retry_after_seconds    = 60
    }
    game_balance = {
      xp_multiplier   = 1.0
      gold_multiplier = 1.0
      drop_rate_boost = false
    }
    circuit_breakers = {
      google_play_error_threshold_pct = 20.0
      google_play_timeout_sec         = 3.0
      reconciliation_delay_sec        = 15
    }
    dr_mode = {
      warmup_active = false
      traffic_pct   = 100
    }
  })
}

# Deployment strategy: Linear 20% growth over 5 minutes with 5 minutes bake time per Section 8.5
resource "aws_appconfig_deployment_strategy" "liveops" {
  count                          = var.enable_appconfig ? 1 : 0
  name                           = "${local.cluster_full_name}-canary-strategy"
  description                    = "Gradual Canary 20% growth over 5 mins with 5 min bake time for LiveOps changes"
  deployment_duration_in_minutes = 5
  growth_factor                  = 20.0
  growth_type                    = "LINEAR"
  final_bake_time_in_minutes     = 5
  replicate_to                   = "NONE"

  tags = merge(local.common_tags, {
    Name = "${local.cluster_full_name}-canary-strategy"
  })
}

resource "aws_appconfig_deployment" "liveops" {
  count                    = var.enable_appconfig ? 1 : 0
  application_id           = aws_appconfig_application.liveops[0].id
  environment_id           = aws_appconfig_environment.liveops[0].environment_id
  configuration_profile_id = aws_appconfig_configuration_profile.runtime_config[0].configuration_profile_id
  configuration_version    = aws_appconfig_hosted_configuration_version.runtime_config[0].version_number
  deployment_strategy_id   = aws_appconfig_deployment_strategy.liveops[0].id
  description              = "LiveOps and Load Shedding baseline active deployment"

  tags = merge(local.common_tags, {
    Name = "${local.cluster_full_name}-active-deployment"
  })
}
