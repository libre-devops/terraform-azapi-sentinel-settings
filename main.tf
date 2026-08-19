locals {
  # Dependency threading, not data: referencing var.sentinel_onboarding_id here makes every setting
  # wait for whatever resource the caller passed as it (the Sentinel onboarding state), because
  # module input expressions carry graph edges. Both branches yield the same value on purpose; only
  # the edge matters. Without it, settings on a freshly onboarded workspace race the onboarding and
  # the first call answers 400 not-onboarded.
  parent_workspace_id = var.sentinel_onboarding_id == null ? var.workspace_id : var.workspace_id

  # Each settings kind is a workspace singleton whose resource NAME is the kind, so these become
  # single-entry maps rather than counts and every reference stays name-addressed.
  ueba_map             = var.ueba == null ? {} : { Ueba = var.ueba }
  entity_analytics_map = var.entity_analytics == null ? {} : { EntityAnalytics = var.entity_analytics }
  anomalies_map        = var.anomalies_enabled ? { Anomalies = true } : {}
  eyes_on_map          = var.eyes_on_enabled ? { EyesOn = true } : {}

  # Deterministic resource names. Entity queries are GUID-named children in the portal; here the map
  # key stays the readable handle and the deployed name derives from it with uuidv5, so it is stable
  # across plans and applies with no random provider, and overridable per query for imports of
  # activities that already exist.
  entity_query_names = {
    for key, query in var.entity_queries :
    key => coalesce(query.name, uuidv5("url", "https://libredevops.org/sentinel-entity-query/${key}"))
  }
}

# UEBA. dataSources is the whole writable surface; isEnabled is read only and follows the resource's
# existence, so a PUT enables and a DELETE disables.
resource "azapi_resource" "ueba" {
  for_each = local.ueba_map

  type      = "Microsoft.SecurityInsights/settings@${var.api_version}"
  name      = each.key
  parent_id = local.parent_workspace_id

  body = {
    kind = "Ueba"
    properties = {
      dataSources = each.value.data_sources
    }
  }

  schema_validation_enabled = var.schema_validation_enabled

  retry = var.retry_error_message_regex == null ? null : { error_message_regex = var.retry_error_message_regex }

  timeouts {
    create = var.resource_timeouts.create
    read   = var.resource_timeouts.read
    update = var.resource_timeouts.update
    delete = var.resource_timeouts.delete
  }
}

# Entity analytics: which identity directories sync into IdentityInfo.
resource "azapi_resource" "entity_analytics" {
  for_each = local.entity_analytics_map

  type      = "Microsoft.SecurityInsights/settings@${var.api_version}"
  name      = each.key
  parent_id = local.parent_workspace_id

  body = {
    kind = "EntityAnalytics"
    properties = {
      entityProviders = each.value.entity_providers
    }
  }

  schema_validation_enabled = var.schema_validation_enabled

  retry = var.retry_error_message_regex == null ? null : { error_message_regex = var.retry_error_message_regex }

  timeouts {
    create = var.resource_timeouts.create
    read   = var.resource_timeouts.read
    update = var.resource_timeouts.update
    delete = var.resource_timeouts.delete
  }
}

# Anomalies and EyesOn carry no writable properties at all: the empty properties object is the
# documented request body, and presence is the entire toggle.
resource "azapi_resource" "anomalies" {
  for_each = local.anomalies_map

  type      = "Microsoft.SecurityInsights/settings@${var.api_version}"
  name      = each.key
  parent_id = local.parent_workspace_id

  body = {
    kind       = "Anomalies"
    properties = {}
  }

  schema_validation_enabled = var.schema_validation_enabled

  retry = var.retry_error_message_regex == null ? null : { error_message_regex = var.retry_error_message_regex }

  timeouts {
    create = var.resource_timeouts.create
    read   = var.resource_timeouts.read
    update = var.resource_timeouts.update
    delete = var.resource_timeouts.delete
  }
}

resource "azapi_resource" "eyes_on" {
  for_each = local.eyes_on_map

  type      = "Microsoft.SecurityInsights/settings@${var.api_version}"
  name      = each.key
  parent_id = local.parent_workspace_id

  body = {
    kind       = "EyesOn"
    properties = {}
  }

  schema_validation_enabled = var.schema_validation_enabled

  retry = var.retry_error_message_regex == null ? null : { error_message_regex = var.retry_error_message_regex }

  timeouts {
    create = var.resource_timeouts.create
    read   = var.resource_timeouts.read
    update = var.resource_timeouts.update
    delete = var.resource_timeouts.delete
  }
}

# Custom entity activities. Optional properties overlay through merge so a null is never sent, which
# matters because the API treats an explicit null differently from an absent property.
resource "azapi_resource" "entity_queries" {
  for_each = var.entity_queries

  type      = "Microsoft.SecurityInsights/entityQueries@${var.api_version}"
  name      = local.entity_query_names[each.key]
  parent_id = local.parent_workspace_id

  body = {
    kind = "Activity"
    properties = merge(
      {
        title                   = each.value.title
        content                 = each.value.content
        inputEntityType         = each.value.input_entity_type
        requiredInputFieldsSets = each.value.required_input_fields_sets
        enabled                 = each.value.enabled

        queryDefinitions = {
          query = each.value.query
        }
      },
      each.value.description != null ? { description = each.value.description } : {},
      each.value.entities_filter != null ? { entitiesFilter = each.value.entities_filter } : {},
    )
  }

  schema_validation_enabled = var.schema_validation_enabled

  retry = var.retry_error_message_regex == null ? null : { error_message_regex = var.retry_error_message_regex }

  timeouts {
    create = var.resource_timeouts.create
    read   = var.resource_timeouts.read
    update = var.resource_timeouts.update
    delete = var.resource_timeouts.delete
  }
}
