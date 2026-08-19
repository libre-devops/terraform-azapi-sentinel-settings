locals {
  # The entity fields each activity actually substitutes, taken from both the query and the timeline
  # content, against the fields the entity is required to carry for the activity to run at all.
  entity_query_substitutions = {
    for key, query in var.entity_queries :
    key => distinct(flatten([
      regexall("\\{\\{Entity\\.([A-Za-z0-9_]+)\\}\\}", query.query),
      regexall("\\{\\{Entity\\.([A-Za-z0-9_]+)\\}\\}", query.content),
    ]))
  }

  # A field counts as guaranteed only when EVERY alternative field set contains it. The sets are
  # alternatives, so the activity runs as soon as an entity satisfies any one of them; a field named
  # in only some of them is absent whenever the entity matched through one of the others.
  entity_query_unguaranteed_fields = {
    for key, substitutions in local.entity_query_substitutions :
    key => toset([
      for field in substitutions : field
      if !alltrue([
        for field_set in var.entity_queries[key].required_input_fields_sets : contains(field_set, field)
      ])
    ])
  }
}

# check blocks run after plan and apply and warn without blocking. Both of these describe a
# configuration that deploys cleanly and then quietly does nothing useful, which is the failure mode
# that costs the most time to find on an entity page.

# An activity that substitutes a field which is not in every required field set will render that
# substitution empty whenever the entity matched through a set that lacks it. The query still runs
# and the timeline row still appears, just wrong, which is worse than not appearing at all.
check "entity_query_substitutions_are_guaranteed" {
  assert {
    condition     = alltrue([for key, missing in local.entity_query_unguaranteed_fields : length(missing) == 0])
    error_message = "These entity queries substitute fields that are not guaranteed by EVERY required input field set, so the substitution renders empty when the entity matched through a set that omits them (advisory): ${join("; ", [for key, missing in local.entity_query_unguaranteed_fields : "${key} -> ${join(", ", sort(tolist(missing)))}" if length(missing) > 0])}"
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
