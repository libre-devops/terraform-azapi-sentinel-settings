output "enabled_settings" {
  description = "The settings kinds enabled by this example, sorted. The line worth reviewing in a pull request, because each is a workspace-wide behaviour change."
  value       = module.sentinel_settings.enabled_settings
}

output "ueba_id" {
  description = "Resource id of the UEBA setting."
  value       = module.sentinel_settings.ueba_id
}

output "ueba_data_sources" {
  description = "The data sources UEBA enriches."
  value       = module.sentinel_settings.ueba_data_sources
}

output "entity_analytics_id" {
  description = "Resource id of the entity analytics setting."
  value       = module.sentinel_settings.entity_analytics_id
}

output "entity_analytics_providers" {
  description = "The identity providers synced into IdentityInfo."
  value       = module.sentinel_settings.entity_analytics_providers
}

output "anomalies_id" {
  description = "Resource id of the Anomalies setting."
  value       = module.sentinel_settings.anomalies_id
}

output "eyes_on_id" {
  description = "Resource id of the EyesOn setting."
  value       = module.sentinel_settings.eyes_on_id
}

output "entity_query_ids" {
  description = "Map of the caller's handle to the entity query resource id."
  value       = module.sentinel_settings.entity_query_ids
}

output "entity_query_names" {
  description = "Map of the caller's handle to the deployed GUID name, needed to import or cross-reference an activity."
  value       = module.sentinel_settings.entity_query_names
}
