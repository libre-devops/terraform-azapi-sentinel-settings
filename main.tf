locals {
  # Both branches give the workspace id. Reading the onboarding id makes everything here wait for it.
  workspace_id = var.sentinel_onboarding_id == null ? var.workspace_id : var.workspace_id

  settings_type = "Microsoft.SecurityInsights/settings@${var.api_version}"

  # A setting's name is its kind. The lists are sorted because azapi compares them by position.
  settings = merge(
    var.entity_analytics == null ? {} : { EntityAnalytics = { entityProviders = sort(var.entity_analytics.entity_providers) } },
    var.ueba == null ? {} : { Ueba = { dataSources = sort(var.ueba.data_sources) } },
  )

  switches = {
    for kind, on in { Anomalies = var.anomalies_enabled, EyesOn = var.eyes_on_enabled } : kind => on if on != null
  }

  # Sentinel names an activity with a GUID. This one comes from the map key, so it never changes by itself.
  entity_query_names = {
    for key, query in var.entity_queries :
    key => coalesce(query.name, uuidv5("url", "https://libredevops.org/sentinel-entity-query/${key}"))
  }

  activity_type = "Microsoft.SecurityInsights/entityQueries@${var.api_version}"

  # null is sent on purpose: azapi sees no change when an attribute is only missing.
  activities = {
    for key, query in var.entity_queries : key => {
      kind = "Activity"
      properties = {
        title                   = query.title
        content                 = query.content
        description             = query.description
        enabled                 = query.enabled
        entitiesFilter          = query.entities_filter
        inputEntityType         = query.input_entity_type
        queryDefinitions        = { query = query.query }
        requiredInputFieldsSets = query.required_input_fields_sets
        templateName            = query.template_name
      }
    }
  }

  retry = length(var.retry_error_message_regex) == 0 ? null : { error_message_regex = var.retry_error_message_regex }
}

# Sentinel refuses an update without the setting's current etag, and azapi_resource does not send it:
# https://github.com/Azure/bicep-types-az/issues/1557. So azapi_resource only creates and deletes the two
# settings and the activities, and azapi_update_resource, which reads the etag first, changes them.
resource "azapi_resource" "entity_analytics" {
  count = var.entity_analytics == null ? 0 : 1

  type      = local.settings_type
  parent_id = local.workspace_id
  name      = "EntityAnalytics"

  body = {
    kind       = "EntityAnalytics"
    properties = local.settings.EntityAnalytics
  }

  schema_validation_enabled = var.schema_validation_enabled
  retry                     = local.retry

  timeouts {
    create = var.resource_timeouts.create
    read   = var.resource_timeouts.read
    update = var.resource_timeouts.update
    delete = var.resource_timeouts.delete
  }

  lifecycle {
    ignore_changes = [body, schema_validation_enabled, type]
  }
}

resource "azapi_resource" "ueba" {
  count = var.ueba == null ? 0 : 1

  type      = local.settings_type
  parent_id = local.workspace_id
  name      = "Ueba"

  body = {
    kind       = "Ueba"
    properties = local.settings.Ueba
  }

  schema_validation_enabled = var.schema_validation_enabled
  retry                     = local.retry

  timeouts {
    create = var.resource_timeouts.create
    read   = var.resource_timeouts.read
    update = var.resource_timeouts.update
    delete = var.resource_timeouts.delete
  }

  lifecycle {
    ignore_changes = [body, schema_validation_enabled, type]
  }

  # UEBA works on the identities that entity analytics syncs.
  depends_on = [azapi_resource.entity_analytics]
}

resource "azapi_update_resource" "setting" {
  for_each = local.settings

  type      = local.settings_type
  parent_id = local.workspace_id
  name      = each.key

  body = {
    kind       = each.key
    properties = each.value
  }

  retry = local.retry

  timeouts {
    create = var.resource_timeouts.create
    read   = var.resource_timeouts.read
    update = var.resource_timeouts.update
    delete = var.resource_timeouts.delete
  }

  depends_on = [azapi_resource.entity_analytics, azapi_resource.ueba]
}

# Sentinel turns Anomalies and EyesOn on when it onboards a workspace, so there is nothing to create. The setting
# being there is what turns it on, and deleting it turns it off.
resource "azapi_resource_action" "switch" {
  for_each = local.switches

  type        = local.settings_type
  resource_id = "${local.workspace_id}/providers/Microsoft.SecurityInsights/settings/${each.key}"
  method      = each.value ? "PUT" : "DELETE"
  body        = each.value ? { kind = each.key, properties = {} } : null

  retry = local.retry

  timeouts {
    create = var.resource_timeouts.create
    read   = var.resource_timeouts.read
    update = var.resource_timeouts.update
    delete = var.resource_timeouts.delete
  }
}

# An action never looks at its setting again. This read is for the check that does, in checks.tf. A setting that is
# off is not there, and neither is one of a workspace that has been deleted.
data "azapi_resource" "switch" {
  for_each = local.switches

  type                   = local.settings_type
  resource_id            = "${local.workspace_id}/providers/Microsoft.SecurityInsights/settings/${each.key}"
  ignore_not_found       = true
  response_export_values = { on = "properties.isEnabled" }

  retry = local.retry

  timeouts {
    read = var.resource_timeouts.read
  }

  depends_on = [azapi_resource_action.switch]
}

# The time of the plan that first set a switch. In that plan the check has nothing to compare yet, and a check
# that cannot be decided fails a caller's plan-only terraform test.
resource "terraform_data" "first_plan" {
  count = length(local.switches) == 0 ? 0 : 1

  input = plantimestamp()

  lifecycle {
    ignore_changes = [input]
  }
}

resource "azapi_resource" "entity_queries" {
  for_each = local.activities

  type      = local.activity_type
  parent_id = local.workspace_id
  name      = local.entity_query_names[each.key]
  body      = each.value

  # azapi does not notice a filter that is taken out, so an activity whose filters change is deleted and created
  # again, under the same GUID.
  replace_triggers_external_values = [each.value.properties.entitiesFilter]

  schema_validation_enabled = var.schema_validation_enabled
  retry                     = local.retry

  timeouts {
    create = var.resource_timeouts.create
    read   = var.resource_timeouts.read
    update = var.resource_timeouts.update
    delete = var.resource_timeouts.delete
  }

  lifecycle {
    ignore_changes = [body, schema_validation_enabled, type]
  }
}

resource "azapi_update_resource" "entity_query" {
  for_each = local.activities

  type      = local.activity_type
  parent_id = local.workspace_id
  name      = local.entity_query_names[each.key]
  body      = each.value

  retry = local.retry

  timeouts {
    create = var.resource_timeouts.create
    read   = var.resource_timeouts.read
    update = var.resource_timeouts.update
    delete = var.resource_timeouts.delete
  }

  depends_on = [azapi_resource.entity_queries]
}
