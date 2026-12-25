output "disabled_settings" {
  description = "The settings this example turns off."
  value       = module.sentinel_settings.disabled_settings
}

output "enabled_settings" {
  description = "The settings this example turns on."
  value       = module.sentinel_settings.enabled_settings
}

output "entity_analytics_id" {
  description = "Resource id of the entity analytics setting."
  value       = module.sentinel_settings.entity_analytics_id
}

output "entity_analytics_providers" {
  description = "The directories entity analytics syncs users from."
  value       = module.sentinel_settings.entity_analytics_providers
}

output "entity_query_ids" {
  description = "Map of activity key to resource id."
  value       = module.sentinel_settings.entity_query_ids
}

output "entity_query_names" {
  description = "Map of activity key to its name in Sentinel, a GUID."
  value       = module.sentinel_settings.entity_query_names
}

output "ueba_data_sources" {
  description = "The tables UEBA reads."
  value       = module.sentinel_settings.ueba_data_sources
}

output "ueba_id" {
  description = "Resource id of the UEBA setting."
  value       = module.sentinel_settings.ueba_id
}
