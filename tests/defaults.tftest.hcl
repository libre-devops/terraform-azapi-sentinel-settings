# Plan-time tests for the module. The azapi provider is mocked, so no credentials and no cloud
# calls are needed:
#   terraform init -backend=false && terraform test

mock_provider "azapi" {}

variables {
  workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.OperationalInsights/workspaces/law-ldo-uks-tst-soc"
}

# ---------------------------------------------------------------------------------------------
# Defaults. Every setting is opt in, so a bare call touches nothing. That matters because these are
# workspace-wide behaviour changes and an accidental default would be an expensive one.
# ---------------------------------------------------------------------------------------------
run "bare_call_enables_nothing" {
  command = plan

  assert {
    condition     = length(azapi_resource.ueba) == 0
    error_message = "UEBA should be unmanaged by default."
  }

  assert {
    condition     = length(azapi_resource.entity_analytics) == 0
    error_message = "Entity analytics should be unmanaged by default."
  }

  assert {
    condition     = length(azapi_resource.anomalies) == 0
    error_message = "Anomalies should be off by default."
  }

  assert {
    condition     = length(azapi_resource.eyes_on) == 0
    error_message = "EyesOn should be off by default, because it is a data governance decision."
  }

  assert {
    condition     = length(output.enabled_settings) == 0
    error_message = "enabled_settings should be empty for a bare call."
  }
}

run "rejects_a_workspace_id_that_is_not_a_workspace" {
  command = plan

  variables {
    workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc"
  }

  expect_failures = [var.workspace_id]
}

run "rejects_a_malformed_api_version" {
  command = plan

  variables {
    api_version = "latest"
  }

  expect_failures = [var.api_version]
}

# ---------------------------------------------------------------------------------------------
# The settings kinds. The resource name IS the kind, which is what makes each one a singleton.
# ---------------------------------------------------------------------------------------------
run "ueba_and_entity_analytics_carry_their_kind_as_the_name" {
  command = plan

  variables {
    ueba = {
      data_sources = ["SigninLogs", "AuditLogs", "SecurityEvent"]
    }

    entity_analytics = {
      entity_providers = ["AzureActiveDirectory"]
    }
  }

  assert {
    condition     = azapi_resource.ueba["Ueba"].name == "Ueba"
    error_message = "The UEBA setting's resource name should be its kind."
  }

  assert {
    condition     = azapi_resource.ueba["Ueba"].body.kind == "Ueba"
    error_message = "The UEBA body should declare the Ueba kind."
  }

  assert {
    condition     = azapi_resource.ueba["Ueba"].body.properties.dataSources == tolist(["SigninLogs", "AuditLogs", "SecurityEvent"])
    error_message = "The UEBA data sources should pass through in the order given."
  }

  assert {
    condition     = azapi_resource.entity_analytics["EntityAnalytics"].body.properties.entityProviders == tolist(["AzureActiveDirectory"])
    error_message = "The entity providers should pass through."
  }

  assert {
    condition     = azapi_resource.ueba["Ueba"].parent_id == var.workspace_id
    error_message = "Settings are children of the workspace."
  }
}

run "anomalies_and_eyes_on_send_an_empty_property_bag" {
  command = plan

  variables {
    anomalies_enabled = true
    eyes_on_enabled   = true
  }

  assert {
    condition     = azapi_resource.anomalies["Anomalies"].body.kind == "Anomalies"
    error_message = "The Anomalies setting should declare its kind."
  }

  assert {
    condition     = azapi_resource.eyes_on["EyesOn"].name == "EyesOn"
    error_message = "The EyesOn setting's resource name should be its kind."
  }

  assert {
    condition     = output.enabled_settings == tolist(["Anomalies", "EyesOn"])
    error_message = "enabled_settings should list every enabled kind, sorted."
  }
}

run "enabled_settings_reports_every_kind" {
  command = plan

  variables {
    anomalies_enabled = true

    ueba = {
      data_sources = ["SigninLogs"]
    }

    entity_analytics = {
      entity_providers = ["AzureActiveDirectory"]
    }
  }

  assert {
    condition     = output.enabled_settings == tolist(["Anomalies", "EntityAnalytics", "Ueba"])
    error_message = "enabled_settings should cover all four kinds and stay sorted."
  }
}

run "rejects_an_unknown_ueba_data_source" {
  command = plan

  variables {
    ueba = {
      data_sources = ["SigninLogs", "OfficeActivity"]
    }
  }

  expect_failures = [var.ueba]
}

run "rejects_empty_ueba_data_sources" {
  command = plan

  variables {
    ueba = {
      data_sources = []
    }
  }

  expect_failures = [var.ueba]
}

run "rejects_duplicate_ueba_data_sources" {
  command = plan

  variables {
    ueba = {
      data_sources = ["SigninLogs", "SigninLogs"]
    }
  }

  expect_failures = [var.ueba]
}

run "rejects_an_unknown_entity_provider" {
  command = plan

  variables {
    entity_analytics = {
      entity_providers = ["Okta"]
    }
  }

  expect_failures = [var.entity_analytics]
}

# ---------------------------------------------------------------------------------------------
# Entity queries.
# ---------------------------------------------------------------------------------------------
run "entity_query_derives_a_stable_name_and_builds_its_body" {
  command = plan

  variables {
    entity_queries = {
      failed-logons = {
        title             = "Failed sign-ins"
        content           = "{{Count}} failed sign-ins with result {{ResultType}}"
        input_entity_type = "Account"

        query = <<-KQL
          SigninLogs
          | where UserPrincipalName =~ '{{Account_Name}}@{{Account_UPNSuffix}}'
          | where ResultType != "0"
          | project TimeGenerated, UserPrincipalName, ResultType
        KQL

        required_input_fields_sets = [["Account_Name", "Account_UPNSuffix"]]
        description                = "Failed sign-ins for this account, so a password spray shows on the entity timeline."
      }
    }
  }

  assert {
    condition     = azapi_resource.entity_queries["failed-logons"].name == "2ea5bd3f-4256-5c42-8109-804d24652c15"
    error_message = "The entity query name should be a uuidv5 derived deterministically from the map key, so it is stable across plans without a random provider."
  }

  assert {
    condition     = azapi_resource.entity_queries["failed-logons"].body.kind == "Activity"
    error_message = "Only the Activity kind is creatable, so the body should always declare it."
  }

  assert {
    condition     = azapi_resource.entity_queries["failed-logons"].body.properties.inputEntityType == "Account"
    error_message = "The source entity type should pass through."
  }

  assert {
    condition     = azapi_resource.entity_queries["failed-logons"].body.properties.enabled == true
    error_message = "An entity query should default to enabled."
  }

  assert {
    condition     = azapi_resource.entity_queries["failed-logons"].body.properties.requiredInputFieldsSets == tolist([tolist(["Account_Name", "Account_UPNSuffix"])])
    error_message = "The required input field sets should pass through as a list of lists."
  }

  assert {
    condition     = strcontains(azapi_resource.entity_queries["failed-logons"].body.properties.queryDefinitions.query, "SigninLogs")
    error_message = "The KQL should be nested under queryDefinitions.query, which is where the API expects it."
  }
}

run "entity_query_name_can_be_overridden_for_adoption" {
  command = plan

  variables {
    entity_queries = {
      failed-logons = {
        title                      = "Failed sign-ins"
        content                    = "{{Count}} failed sign-ins"
        input_entity_type          = "Account"
        query                      = "SigninLogs | where UserId == '{{Account_AadUserId}}'"
        required_input_fields_sets = [["Account_AadUserId"]]
        name                       = "11111111-2222-3333-4444-555555555555"
      }
    }
  }

  assert {
    condition     = azapi_resource.entity_queries["failed-logons"].name == "11111111-2222-3333-4444-555555555555"
    error_message = "An explicit name should win over the derived one, so an existing activity can be adopted."
  }
}

run "entity_query_omits_absent_optional_properties" {
  command = plan

  variables {
    entity_queries = {
      process-tree = {
        title                      = "Process tree"
        content                    = "{{Count}} starts of {{FileName}}"
        input_entity_type          = "Host"
        query                      = "DeviceProcessEvents | where DeviceName =~ '{{Host_HostName}}.{{Host_DnsDomain}}'"
        required_input_fields_sets = [["Host_HostName", "Host_DnsDomain"]]
      }
    }
  }

  assert {
    condition     = !can(azapi_resource.entity_queries["process-tree"].body.properties.description)
    error_message = "An absent description should be omitted from the body, not sent as null, because the API treats the two differently."
  }

  assert {
    condition     = !can(azapi_resource.entity_queries["process-tree"].body.properties.entitiesFilter)
    error_message = "An absent entities filter should be omitted from the body."
  }

  assert {
    condition     = azapi_resource.entity_queries["process-tree"].name == "7d728686-1536-58ce-b778-56daaa353d8f"
    error_message = "Each map key should derive its own stable name."
  }
}

run "rejects_an_unknown_entity_type" {
  command = plan

  variables {
    entity_queries = {
      bad-type = {
        title                      = "Bad"
        content                    = "Bad"
        input_entity_type          = "Kubernetes"
        query                      = "SigninLogs"
        required_input_fields_sets = [["Account_Name"]]
      }
    }
  }

  expect_failures = [var.entity_queries]
}

run "rejects_an_entity_query_with_no_required_field_sets" {
  command = plan

  variables {
    entity_queries = {
      never-matches = {
        title                      = "Never matches"
        content                    = "Never"
        input_entity_type          = "Account"
        query                      = "SigninLogs"
        required_input_fields_sets = []
      }
    }
  }

  expect_failures = [var.entity_queries]
}

run "rejects_an_entity_query_with_an_empty_field_set" {
  command = plan

  variables {
    entity_queries = {
      empty-set = {
        title                      = "Empty set"
        content                    = "Empty"
        input_entity_type          = "Account"
        query                      = "SigninLogs"
        required_input_fields_sets = [["Account_Name"], []]
      }
    }
  }

  expect_failures = [var.entity_queries]
}

run "rejects_a_blank_query" {
  command = plan

  variables {
    entity_queries = {
      blank = {
        title                      = "Blank"
        content                    = "Blank"
        input_entity_type          = "Account"
        query                      = "   "
        required_input_fields_sets = [["Account_Name"]]
      }
    }
  }

  expect_failures = [var.entity_queries]
}

# ---------------------------------------------------------------------------------------------
# The checks, which warn and never stop a run.
# ---------------------------------------------------------------------------------------------
run "warns_about_an_activity_that_names_no_identifier" {
  command = plan

  variables {
    entity_queries = {
      everybody = {
        title                      = "Failed sign-ins"
        content                    = "{{Count}} failed sign-ins"
        input_entity_type          = "Account"
        query                      = "SigninLogs | where UserPrincipalName =~ '{{Entity.Name}}'"
        required_input_fields_sets = [["Account_Name"]]
      }
    }
  }

  expect_failures = [check.entity_queries_name_their_entity]
}

run "warns_about_an_identifier_that_no_set_asks_for" {
  command = plan

  variables {
    entity_queries = {
      failed-logons = {
        title                      = "Failed sign-ins"
        content                    = "{{Count}} failed sign-ins"
        input_entity_type          = "Account"
        query                      = "SigninLogs | where UserPrincipalName =~ '{{Account_Name}}@{{Account_UPNSuffix}}'"
        required_input_fields_sets = [["Account_Name"], ["Account_AadUserId"]]
      }
    }
  }

  expect_failures = [check.entity_query_identifiers_are_required]
}

# Several ways to find the same host, joined with or, each asked for by one of the sets.
run "alternative_identifiers_do_not_warn" {
  command = plan

  variables {
    entity_queries = {
      accounts-deleted = {
        title             = "Accounts deleted"
        content           = "On {{Computer}} the account {{TargetAccount}} was deleted"
        input_entity_type = "Host"

        query = <<-KQL
          SecurityEvent
          | where EventID == 4726
          | where (Computer startswith '{{Host_HostName}}.' and Computer endswith '.{{Host_DnsDomain}}') or SourceComputerId == '{{ Host_OMSAgentID }}'
          | project TimeGenerated, Computer, TargetAccount
        KQL

        required_input_fields_sets = [["Host_HostName", "Host_DnsDomain"], ["Host_OMSAgentID"]]
      }
    }
  }

  assert {
    condition     = local.entity_query_identifiers["accounts-deleted"] == tolist(["Host_HostName", "Host_DnsDomain", "Host_OMSAgentID"])
    error_message = "Every identifier of the host in the query should be found, with or without spaces in the braces."
  }
}

run "warns_about_ueba_without_entity_analytics" {
  command = plan

  variables {
    ueba = {
      data_sources = ["SigninLogs"]
    }
  }

  expect_failures = [check.ueba_has_entity_analytics]
}
