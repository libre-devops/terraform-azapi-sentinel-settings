output "disabled_settings" {
  description = "The kinds of the settings this module turns off, sorted."
  value       = [for kind, on in local.switches : kind if !on]
}

output "enabled_settings" {
  description = "The kinds of the settings this module turns on, sorted."
  value       = sort(concat(keys(local.settings), [for kind, on in local.switches : kind if on]))
}

output "entity_analytics_id" {
  description = "Resource id of the entity analytics setting, or null when entity_analytics is not given."
  value       = one(azapi_resource.entity_analytics[*].id)
}

output "entity_analytics_providers" {
  description = "The directories entity analytics syncs users from, sorted, or an empty list when entity_analytics is not given."
  value       = try(local.settings.EntityAnalytics.entityProviders, [])
}

output "entity_query_ids" {
  description = "Map of your key for each activity to its resource id."
  value       = { for key, query in azapi_resource.entity_queries : key => query.id }
}

output "entity_query_names" {
  description = "Map of your key for each activity to its name in Sentinel, a GUID."
  value       = local.entity_query_names
}

output "ueba_data_sources" {
  description = "The tables UEBA reads, sorted, or an empty list when ueba is not given."
  value       = try(local.settings.Ueba.dataSources, [])
}

output "ueba_id" {
  description = "Resource id of the UEBA setting, or null when ueba is not given."
  value       = one(azapi_resource.ueba[*].id)
}
