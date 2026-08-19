output "enabled_settings" {
  description = "The settings kinds enabled by this example."
  value       = module.sentinel_settings.enabled_settings
}

output "entity_analytics_id" {
  description = "Resource id of the entity analytics setting."
  value       = module.sentinel_settings.entity_analytics_id
}
