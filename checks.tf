locals {
  # The identifiers of its own entity that each activity uses in its query, such as Account_Name in
  # '{{Account_Name}}'.
  entity_query_identifiers = {
    for key, query in var.entity_queries :
    key => distinct(flatten(regexall("\\{\\{\\s*(${query.input_entity_type}_[A-Za-z0-9]+)\\s*\\}\\}", query.query)))
  }

  # Only for users and hosts, because those are the entities Microsoft documents identifiers for.
  entity_queries_without_identifier = sort([
    for key, query in var.entity_queries : key
    if contains(["Account", "Host"], query.input_entity_type) && length(local.entity_query_identifiers[key]) == 0
  ])

  # Identifiers a query uses that none of its required sets asks for.
  entity_query_unrequired_identifiers = {
    for key, identifiers in local.entity_query_identifiers :
    key => sort(setsubtract(identifiers, flatten(var.entity_queries[key].required_input_fields_sets)))
  }
}

# check blocks run after plan and apply and warn without blocking. Each of these describes a
# configuration that can deploy cleanly and then quietly do nothing useful, which is the failure
# that costs the most time to find on an entity page.

# Sentinel needs at least one identifier in the query, because that is what ties a row to the user or
# host whose page is open.
check "entity_queries_name_their_entity" {
  assert {
    condition     = length(local.entity_queries_without_identifier) == 0
    error_message = "These activities name no identifier of the user or host in their query, and Microsoft Sentinel needs at least one: ${join(", ", local.entity_queries_without_identifier)}. Write it like {{Account_Name}} or {{Host_HostName}}."
  }
}

# The required sets decide which entities an activity runs for. An identifier that none of them asks
# for can be missing on any of those entities, and the query then compares with nothing.
check "entity_query_identifiers_are_required" {
  assert {
    condition     = alltrue([for identifiers in local.entity_query_unrequired_identifiers : length(identifiers) == 0])
    error_message = "These activities use identifiers that none of their required_input_fields_sets asks for, so they also run for entities that do not have them: ${join("; ", [for key, identifiers in local.entity_query_unrequired_identifiers : "${key} (${join(", ", identifiers)})" if length(identifiers) > 0])}. Add each identifier to the set it belongs to."
  }
}

# UEBA builds its behavioural baselines on identities, and the identities come from the entity
# analytics sync into IdentityInfo. Enabling UEBA without it leaves the enrichment with nothing to
# resolve against, which presents as UEBA appearing to work while producing thin results.
check "ueba_has_entity_analytics" {
  assert {
    condition     = var.ueba == null ? true : var.entity_analytics != null
    error_message = "UEBA is enabled but entity_analytics is unset, so no identity directory is syncing into IdentityInfo for it to enrich against. Set entity_analytics unless another module or a manual configuration already owns that setting."
  }
}
