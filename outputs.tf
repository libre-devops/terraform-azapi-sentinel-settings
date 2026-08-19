output "ueba_id" {
  description = "Resource id of the UEBA setting, or null when unmanaged."
  value       = try(azapi_resource.ueba["Ueba"].id, null)
}

output "ueba_data_sources" {
  description = "The data sources UEBA enriches, or an empty list when unmanaged. Useful as the input to a check that a connector exists for each one."
  value       = try(var.ueba.data_sources, [])
}

output "entity_analytics_id" {
  description = "Resource id of the entity analytics setting, or null when unmanaged."
  value       = try(azapi_resource.entity_analytics["EntityAnalytics"].id, null)
}

output "entity_analytics_providers" {
  description = "The identity providers synced into IdentityInfo, or an empty list when unmanaged."
  value       = try(var.entity_analytics.entity_providers, [])
}

output "anomalies_id" {
  description = "Resource id of the Anomalies setting, or null when it is not enabled by this module."
  value       = try(azapi_resource.anomalies["Anomalies"].id, null)
}

output "eyes_on_id" {
  description = "Resource id of the EyesOn setting, or null when it is not enabled by this module."
  value       = try(azapi_resource.eyes_on["EyesOn"].id, null)
}

output "enabled_settings" {
  description = "The settings kinds this module currently has enabled, sorted. This is the line worth reviewing in a pull request, because each of these is a workspace-wide behaviour change."
  value = sort(concat(
    keys(azapi_resource.ueba),
    keys(azapi_resource.entity_analytics),
    keys(azapi_resource.anomalies),
    keys(azapi_resource.eyes_on),
  ))
}

output "entity_queries" {
  description = "The full entity query objects, keyed by the caller's handle."
  value       = azapi_resource.entity_queries
}

output "entity_query_ids" {
  description = "Map of the caller's handle to the entity query resource id."
  value       = { for key, query in azapi_resource.entity_queries : key => query.id }
}

output "entity_query_names" {
  description = "Map of the caller's handle to the deployed resource name, which is a GUID derived from the handle unless overridden. Needed to import or cross-reference an activity."
  value       = local.entity_query_names
}
