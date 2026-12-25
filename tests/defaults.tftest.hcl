# The module with a mocked azapi provider, so there is no sign-in and no request:
#   terraform init -backend=false && terraform test

mock_provider "azapi" {}

variables {
  workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-dev-001/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-dev-001"
}

# ---------------------------------------------------------------------------------------------
# What is sent
# ---------------------------------------------------------------------------------------------

run "nothing_by_default" {
  command = plan

  assert {
    condition = length(concat(
      azapi_resource.entity_analytics[*], azapi_resource.ueba[*], keys(azapi_update_resource.setting), keys(azapi_resource_action.switch),
      keys(azapi_resource.entity_queries), keys(azapi_update_resource.entity_query), keys(data.azapi_resource.switch), terraform_data.first_plan[*]
    )) == 0
    error_message = "A call with only a workspace_id should manage nothing and read nothing."
  }

  assert {
    condition     = output.entity_analytics_id == null && output.ueba_id == null
    error_message = "The ids should be null."
  }

  assert {
    condition = length(concat(
      output.disabled_settings, output.enabled_settings, output.entity_analytics_providers, output.ueba_data_sources,
      keys(output.entity_query_ids), keys(output.entity_query_names)
    )) == 0
    error_message = "The other outputs should be empty."
  }
}

run "everything_set" {
  command = plan

  variables {
    sentinel_onboarding_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-dev-001/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-dev-001/providers/Microsoft.SecurityInsights/onboardingStates/default"

    anomalies_enabled         = true
    api_version               = "2025-07-01-preview"
    entity_analytics          = { entity_providers = ["AzureActiveDirectory", "ActiveDirectory"] }
    eyes_on_enabled           = false
    resource_timeouts         = { create = "1m", delete = "2m", read = "3m", update = "4m" }
    retry_error_message_regex = ["TooManyRequests", "GatewayTimeout"]
    schema_validation_enabled = false
    ueba                      = { data_sources = ["SigninLogs", "AuditLogs"] }

    entity_queries = {
      processes = {
        title                      = "Process creation"
        content                    = "{{Count}} starts of {{FileName}}"
        description                = "Processes started on this host."
        enabled                    = false
        entities_filter            = { Host_OsFamily = ["Windows"] }
        input_entity_type          = "Host"
        name                       = "00000000-0000-0000-0000-000000000001"
        query                      = "DeviceProcessEvents | where DeviceId == '{{Host_AzureID}}'"
        required_input_fields_sets = [["Host_AzureID"]]
        template_name              = "00000000-0000-0000-0000-000000000002"
      }
    }
  }

  assert {
    condition = jsonencode(azapi_resource.entity_analytics[0].body) == jsonencode({
      kind = "EntityAnalytics", properties = { entityProviders = ["ActiveDirectory", "AzureActiveDirectory"] }
    }) && jsonencode(azapi_update_resource.setting["EntityAnalytics"].body) == jsonencode(azapi_resource.entity_analytics[0].body)
    error_message = "Entity analytics should be created and updated with the directories, sorted."
  }

  assert {
    condition = jsonencode(azapi_resource.ueba[0].body) == jsonencode({
      kind = "Ueba", properties = { dataSources = ["AuditLogs", "SigninLogs"] }
    }) && jsonencode(azapi_update_resource.setting["Ueba"].body) == jsonencode(azapi_resource.ueba[0].body)
    error_message = "UEBA should be created and updated with the tables, sorted."
  }

  assert {
    condition     = azapi_resource_action.switch["Anomalies"].method == "PUT" && jsonencode(azapi_resource_action.switch["Anomalies"].body) == jsonencode({ kind = "Anomalies", properties = {} })
    error_message = "true should send a PUT with an empty property bag."
  }

  assert {
    condition     = azapi_resource_action.switch["EyesOn"].method == "DELETE" && azapi_resource_action.switch["EyesOn"].body == null
    error_message = "false should send a DELETE without a body."
  }

  assert {
    condition = jsonencode([azapi_resource.entity_queries["processes"].body, azapi_update_resource.entity_query["processes"].body]) == jsonencode([for resource in ["created", "updated"] : {
      kind = "Activity"
      properties = {
        title                   = "Process creation"
        content                 = "{{Count}} starts of {{FileName}}"
        description             = "Processes started on this host."
        enabled                 = false
        entitiesFilter          = { Host_OsFamily = ["Windows"] }
        inputEntityType         = "Host"
        queryDefinitions        = { query = "DeviceProcessEvents | where DeviceId == '{{Host_AzureID}}'" }
        requiredInputFieldsSets = [["Host_AzureID"]]
        templateName            = "00000000-0000-0000-0000-000000000002"
      }
    }])
    error_message = "The activity should be sent with every attribute."
  }

  assert {
    condition = alltrue([
      for resource in concat(
        azapi_resource.entity_analytics, azapi_resource.ueba, values(azapi_update_resource.setting), values(azapi_resource.entity_queries), values(azapi_update_resource.entity_query)
      ) : resource.parent_id == var.workspace_id
    ])
    error_message = "Everything should be in the workspace, not in the onboarding state."
  }

  assert {
    condition = jsonencode([
      for resource in concat(
        azapi_resource.entity_analytics, azapi_resource.ueba, values(azapi_update_resource.setting), values(azapi_resource.entity_queries), values(azapi_update_resource.entity_query)
      ) : resource.name
    ]) == jsonencode(["EntityAnalytics", "Ueba", "EntityAnalytics", "Ueba", "00000000-0000-0000-0000-000000000001", "00000000-0000-0000-0000-000000000001"])
    error_message = "A setting's name should be its kind, and an activity should have the name it is given."
  }

  assert {
    condition = alltrue([
      for kind, switch in azapi_resource_action.switch :
      switch.resource_id == "${var.workspace_id}/providers/Microsoft.SecurityInsights/settings/${kind}" && data.azapi_resource.switch[kind].resource_id == switch.resource_id
    ])
    error_message = "A switch should go to the setting of its kind, and its read as well."
  }

  assert {
    condition = alltrue([
      for resource in concat(
        azapi_resource.entity_analytics, azapi_resource.ueba, values(azapi_update_resource.setting), values(azapi_resource_action.switch), values(data.azapi_resource.switch)
      ) : resource.type == "Microsoft.SecurityInsights/settings@2025-07-01-preview"
      ]) && alltrue([
      for resource in [azapi_resource.entity_queries["processes"], azapi_update_resource.entity_query["processes"]] : resource.type == "Microsoft.SecurityInsights/entityQueries@2025-07-01-preview"
    ])
    error_message = "Everything should use api_version."
  }

  assert {
    condition = alltrue([
      for resource in concat(
        azapi_resource.entity_analytics, azapi_resource.ueba, values(azapi_update_resource.setting), values(azapi_resource_action.switch), values(azapi_resource.entity_queries),
        values(azapi_update_resource.entity_query)
      ) : resource.timeouts == { create = "1m", delete = "2m", read = "3m", update = "4m" } && resource.retry.error_message_regex == tolist(["TooManyRequests", "GatewayTimeout"])
    ])
    error_message = "Every resource should have the timeouts and the retries."
  }

  assert {
    condition     = alltrue([for setting in data.azapi_resource.switch : setting.timeouts.read == "3m" && setting.retry.error_message_regex == tolist(["TooManyRequests", "GatewayTimeout"])])
    error_message = "The read of a switch should have the timeout and the retries."
  }

  assert {
    condition     = alltrue([for setting in data.azapi_resource.switch : setting.response_export_values == { on = "properties.isEnabled" } && setting.ignore_not_found])
    error_message = "The read should say whether the setting is on, and not fail when it is not there."
  }

  assert {
    condition = alltrue([
      for resource in concat(azapi_resource.entity_analytics, azapi_resource.ueba, values(azapi_resource.entity_queries)) : !resource.schema_validation_enabled
    ])
    error_message = "schema_validation_enabled should reach every resource that has it."
  }

  assert {
    condition     = output.enabled_settings == tolist(["Anomalies", "EntityAnalytics", "Ueba"]) && jsonencode(output.disabled_settings) == jsonencode(["EyesOn"])
    error_message = "enabled_settings and disabled_settings should name what this call turns on and off."
  }

  assert {
    condition     = jsonencode([output.entity_analytics_providers, output.ueba_data_sources]) == jsonencode([["ActiveDirectory", "AzureActiveDirectory"], ["AuditLogs", "SigninLogs"]])
    error_message = "The outputs should give both lists, sorted."
  }
}

run "entity_analytics_alone" {
  command = plan

  variables {
    entity_analytics = { entity_providers = ["AzureActiveDirectory"] }
  }

  assert {
    condition     = length(azapi_resource.entity_analytics) == 1 && length(azapi_resource.ueba) == 0 && one(keys(azapi_update_resource.setting)) == "EntityAnalytics"
    error_message = "Entity analytics should not need UEBA."
  }
}

run "the_switches_the_other_way_round" {
  command = plan

  variables {
    anomalies_enabled = false
    eyes_on_enabled   = true
  }

  assert {
    condition     = azapi_resource_action.switch["Anomalies"].method == "DELETE" && azapi_resource_action.switch["EyesOn"].method == "PUT" && jsonencode(azapi_resource_action.switch["EyesOn"].body) == jsonencode({ kind = "EyesOn", properties = {} })
    error_message = "Each input should turn its own setting on or off."
  }

  assert {
    condition     = output.enabled_settings == tolist(["EyesOn"]) && jsonencode(output.disabled_settings) == jsonencode(["Anomalies"])
    error_message = "The outputs should follow the switches."
  }
}

run "an_activity_with_the_least" {
  command = plan

  variables {
    entity_queries = {
      failed-logons = {
        title             = "Failed sign-ins"
        content           = "{{Count}} failed sign-ins"
        input_entity_type = "Account"
        query             = "SigninLogs | where UserId == '{{Account_AadUserId}}'"
      }
    }
  }

  assert {
    condition = jsonencode(azapi_resource.entity_queries["failed-logons"].body.properties) == jsonencode({
      title                   = "Failed sign-ins"
      content                 = "{{Count}} failed sign-ins"
      description             = null
      enabled                 = true
      entitiesFilter          = {}
      inputEntityType         = "Account"
      queryDefinitions        = { query = "SigninLogs | where UserId == '{{Account_AadUserId}}'" }
      requiredInputFieldsSets = []
      templateName            = null
    })
    error_message = "An attribute that is not given should be sent empty."
  }

  assert {
    condition     = azapi_resource.entity_queries["failed-logons"].name == "2ea5bd3f-4256-5c42-8109-804d24652c15" && output.entity_query_names == { failed-logons = "2ea5bd3f-4256-5c42-8109-804d24652c15" }
    error_message = "The name should come from the key and never change, because another one replaces the activity."
  }

  assert {
    condition     = jsonencode(azapi_resource.entity_queries["failed-logons"].replace_triggers_external_values) == "[{}]"
    error_message = "Other filters should replace an activity, because azapi does not notice one that is taken out."
  }
}

run "null_means_the_default" {
  command = plan

  variables {
    api_version               = null
    entity_queries            = null
    resource_timeouts         = null
    retry_error_message_regex = null
    schema_validation_enabled = null
    ueba                      = { data_sources = ["SigninLogs"] }
    entity_analytics          = { entity_providers = ["AzureActiveDirectory"] }
  }

  assert {
    condition = (
      azapi_resource.ueba[0].type == "Microsoft.SecurityInsights/settings@2025-10-01-preview"
      && azapi_resource.ueba[0].retry == null
      && azapi_resource.ueba[0].schema_validation_enabled
      && azapi_resource.ueba[0].timeouts == { create = "30m", delete = "30m", read = "5m", update = "30m" }
    )
    error_message = "null should mean the default, not stop the run."
  }

  assert {
    condition     = length(azapi_resource.entity_queries) == 0
    error_message = "entity_queries = null should mean no activities."
  }
}

# ---------------------------------------------------------------------------------------------
# After the first apply. Runs with the same state_key share a state.
# ---------------------------------------------------------------------------------------------

run "the_first_apply" {
  state_key = "settings"

  variables {
    entity_analytics = { entity_providers = ["AzureActiveDirectory"] }
    ueba             = { data_sources = ["AuditLogs", "SigninLogs"] }

    entity_queries = {
      One = {
        title                      = "One"
        content                    = "One"
        description                = "One"
        entities_filter            = { Host_OsFamily = ["Windows", "Linux"] }
        input_entity_type          = "Account"
        query                      = "SigninLogs | where UserId == '{{Account_AadUserId}}' or UserPrincipalName == '{{Account_Name}}@{{Account_UPNSuffix}}'"
        required_input_fields_sets = [["Account_AadUserId"], ["Account_Name", "Account_UPNSuffix"]]
      }

      two = { title = "Two", content = "Two", input_entity_type = "Account", query = "SigninLogs | where UserId == '{{Account_AadUserId}}'" }
    }
  }

  assert {
    condition     = output.ueba_id == azapi_resource.ueba[0].id && output.entity_analytics_id == azapi_resource.entity_analytics[0].id
    error_message = "Each id should be its own setting's."
  }

  assert {
    condition     = output.entity_query_ids == { One = azapi_resource.entity_queries["One"].id, two = azapi_resource.entity_queries["two"].id }
    error_message = "entity_query_ids should have the id of each activity under its key."
  }

  assert {
    condition = jsonencode([
      azapi_resource.entity_queries["One"].body.properties.entitiesFilter, azapi_resource.entity_queries["One"].body.properties.requiredInputFieldsSets
    ]) == jsonencode([{ Host_OsFamily = ["Windows", "Linux"] }, [["Account_AadUserId"], ["Account_Name", "Account_UPNSuffix"]]])
    error_message = "Every value of a filter and every set should be sent."
  }

  assert {
    condition     = output.entity_query_names["One"] == "7256a7fd-a7c2-5bb7-8ed8-a93e083cf7e5"
    error_message = "The name should come from the key as it is written."
  }
}

run "later_changes_go_out_with_the_etag" {
  state_key = "settings"
  command   = plan

  variables {
    api_version               = "2025-07-01-preview"
    entity_analytics          = { entity_providers = ["ActiveDirectory", "AzureActiveDirectory"] }
    schema_validation_enabled = false
    ueba                      = { data_sources = ["SigninLogs"] }

    entity_queries = {
      One = {
        title                      = "Sign-ins"
        content                    = "One"
        entities_filter            = { Host_OsFamily = ["Windows", "Linux"] }
        input_entity_type          = "Account"
        query                      = "SigninLogs | where UserId == '{{Account_AadUserId}}'"
        required_input_fields_sets = [["Account_AadUserId"]]
      }
    }
  }

  assert {
    condition = alltrue([
      for resource in concat(azapi_resource.entity_analytics, azapi_resource.ueba) :
      resource.type == "Microsoft.SecurityInsights/settings@2025-10-01-preview" && resource.schema_validation_enabled
      ]) && jsonencode([azapi_resource.entity_analytics[0].body.properties, azapi_resource.ueba[0].body.properties]) == jsonencode([
      { entityProviders = ["AzureActiveDirectory"] }, { dataSources = ["AuditLogs", "SigninLogs"] }
    ])
    error_message = "azapi_resource should see no change once a setting exists, because it would send it without the etag."
  }

  assert {
    condition = jsonencode({ for kind, setting in azapi_update_resource.setting : kind => [setting.type, setting.body.properties] }) == jsonencode({
      EntityAnalytics = ["Microsoft.SecurityInsights/settings@2025-07-01-preview", { entityProviders = ["ActiveDirectory", "AzureActiveDirectory"] }]
      Ueba            = ["Microsoft.SecurityInsights/settings@2025-07-01-preview", { dataSources = ["SigninLogs"] }]
    })
    error_message = "azapi_update_resource should carry every change."
  }

  assert {
    condition = jsonencode([
      azapi_resource.entity_queries["One"].type, azapi_resource.entity_queries["One"].schema_validation_enabled, azapi_resource.entity_queries["One"].body.properties.title
    ]) == jsonencode(["Microsoft.SecurityInsights/entityQueries@2025-10-01-preview", true, "One"])
    error_message = "azapi_resource should see no change once an activity exists, because it would send it without the etag."
  }

  assert {
    condition = jsonencode([azapi_update_resource.entity_query["One"].type, azapi_update_resource.entity_query["One"].body.properties]) == jsonencode([
      "Microsoft.SecurityInsights/entityQueries@2025-07-01-preview", {
        title                   = "Sign-ins"
        content                 = "One"
        description             = null
        enabled                 = true
        entitiesFilter          = { Host_OsFamily = ["Windows", "Linux"] }
        inputEntityType         = "Account"
        queryDefinitions        = { query = "SigninLogs | where UserId == '{{Account_AadUserId}}'" }
        requiredInputFieldsSets = [["Account_AadUserId"]]
        templateName            = null
      }
    ])
    error_message = "azapi_update_resource should carry every change of an activity, and null for what is taken out."
  }
}

run "another_workspace" {
  state_key = "settings"
  command   = plan

  variables {
    workspace_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-dev-002/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-dev-002"
    entity_analytics = { entity_providers = ["AzureActiveDirectory"] }
    ueba             = { data_sources = ["AuditLogs", "SigninLogs"] }

    entity_queries = {
      two = { title = "Two", content = "Two", input_entity_type = "Account", query = "SigninLogs | where UserId == '{{Account_AadUserId}}'" }
    }
  }

  assert {
    condition = alltrue([
      for resource in concat(
        azapi_resource.entity_analytics, azapi_resource.ueba, values(azapi_update_resource.setting), values(azapi_resource.entity_queries), values(azapi_update_resource.entity_query)
      ) : resource.parent_id == var.workspace_id
    ])
    error_message = "Everything should follow workspace_id to another workspace."
  }
}

# The mock gives the read of the settings no output, and that must not stop a caller's test.
run "a_caller_can_mock_the_provider" {
  state_key = "caller"

  variables {
    eyes_on_enabled = true
  }
}

run "an_apply_warns_about_a_switch_that_is_not_as_asked" {
  state_key = "switches"

  variables {
    anomalies_enabled = true
    eyes_on_enabled   = false
  }

  override_data {
    target = data.azapi_resource.switch
    values = { id = "/settings/on", exists = true, output = { on = true } }
  }

  expect_failures = [check.switches_are_as_asked]

  # This only takes time: plantimestamp() has whole seconds, and the plans below have to fall in a later one.
  assert {
    condition     = bcrypt(var.api_version, 16) != ""
    error_message = "Never shown."
  }
}

run "a_plan_with_the_switches_as_asked_is_silent" {
  state_key = "switches"
  command   = plan

  variables {
    anomalies_enabled = true
    eyes_on_enabled   = false
  }

  override_data {
    target = data.azapi_resource.switch["Anomalies"]
    values = { id = "/settings/Anomalies", exists = true, output = { on = true } }
  }

  override_data {
    target = data.azapi_resource.switch["EyesOn"]
    values = { id = "/settings/EyesOn", exists = false }
  }
}

run "a_plan_warns_about_a_setting_turned_on_elsewhere" {
  state_key = "switches"
  command   = plan

  variables {
    anomalies_enabled = true
    eyes_on_enabled   = false
  }

  override_data {
    target = data.azapi_resource.switch
    values = { id = "/settings/on", exists = true, output = { on = true } }
  }

  expect_failures = [check.switches_are_as_asked]
}

run "a_plan_warns_about_a_setting_turned_off_elsewhere" {
  state_key = "switches"
  command   = plan

  variables {
    anomalies_enabled = true
    eyes_on_enabled   = false
  }

  override_data {
    target = data.azapi_resource.switch
    values = { id = "/settings/off", exists = false }
  }

  expect_failures = [check.switches_are_as_asked]
}

run "a_switch_follows_its_input_later" {
  state_key = "switches"

  variables {
    anomalies_enabled = false
    api_version       = "2025-07-01-preview"
    eyes_on_enabled   = true
  }

  override_data {
    target = data.azapi_resource.switch["Anomalies"]
    values = { id = "/settings/Anomalies", exists = false }
  }

  override_data {
    target = data.azapi_resource.switch["EyesOn"]
    values = { id = "/settings/EyesOn", exists = true, output = { on = true } }
  }

  assert {
    condition = jsonencode({ for kind, switch in azapi_resource_action.switch : kind => [switch.method, switch.type] }) == jsonencode({
      Anomalies = ["DELETE", "Microsoft.SecurityInsights/settings@2025-07-01-preview"]
      EyesOn    = ["PUT", "Microsoft.SecurityInsights/settings@2025-07-01-preview"]
    })
    error_message = "A switch should follow its input after the first apply as well."
  }
}

# ---------------------------------------------------------------------------------------------
# The other checks, which warn and never stop a run
# ---------------------------------------------------------------------------------------------

run "ueba_without_entity_analytics_warns" {
  command = plan

  variables {
    ueba = { data_sources = ["SigninLogs"] }
  }

  expect_failures = [check.ueba_has_entity_analytics]

  assert {
    condition     = length(azapi_resource.entity_analytics) == 0 && length(azapi_resource.ueba) == 1 && one(keys(azapi_update_resource.setting)) == "Ueba"
    error_message = "UEBA should be managed all the same."
  }
}

run "every_table_microsoft_lists_is_known" {
  command = plan

  variables {
    entity_analytics = { entity_providers = ["AzureActiveDirectory"] }

    ueba = {
      data_sources = [
        "AADManagedIdentitySignInLogs", "AADServicePrincipalSignInLogs", "AuditLogs", "AWSCloudTrail", "AWSGuardDuty",
        "AzureActivity", "CommonSecurityLog", "DeviceLogonEvents", "GCPAuditLogs", "Okta_CL", "OktaV2_CL",
        "SecurityEvent", "SigninLogs",
      ]
    }
  }
}

run "an_unknown_table_warns" {
  command = plan

  variables {
    entity_analytics = { entity_providers = ["AzureActiveDirectory"] }
    ueba             = { data_sources = ["SigninLogs", "SignInLogs"] }
  }

  expect_failures = [check.ueba_data_sources_are_known]
}

# Every documented identifier, joined with or, and each asked for by one of the sets.
run "documented_identifiers_do_not_warn" {
  command = plan

  variables {
    entity_queries = {
      account = {
        title                      = "Account"
        content                    = "Account"
        input_entity_type          = "Account"
        query                      = "T | where A == '{{Account_AadUserId}}' or B == '{{Account_Sid}}' or C == '{{Account_Name}}@{{Account_UPNSuffix}}' or D == '{{Account_NTDomain}}\\{{Account_Name}}'"
        required_input_fields_sets = [["Account_AadUserId"], ["Account_Sid"], ["Account_Name", "Account_UPNSuffix"], ["Account_Name", "Account_NTDomain"]]
      }

      host = {
        title                      = "Host"
        content                    = "Host"
        input_entity_type          = "Host"
        query                      = "T | where A == '{{Host_AzureID}}' or B == '{{Host_OMSAgentID}}' or C == '{{Host_HostName}}.{{Host_DnsDomain}}' or D == '{{Host_NTDomain}}\\{{Host_NetBiosName}}'"
        required_input_fields_sets = [["Host_AzureID"], ["Host_OMSAgentID"], ["Host_HostName", "Host_DnsDomain"], ["Host_NetBiosName", "Host_NTDomain"]]
      }

      resource = {
        title                      = "Resource"
        content                    = "Resource"
        input_entity_type          = "AzureResource"
        query                      = "AzureActivity | where _ResourceId =~ '{{AzureResource_ResourceId}}'"
        required_input_fields_sets = [["AzureResource_ResourceId"]]
      }
    }
  }
}

run "an_account_activity_without_an_identifier_warns" {
  command = plan

  variables {
    entity_queries = {
      one = { title = "One", content = "One", input_entity_type = "Account", query = "SigninLogs" }
    }
  }

  expect_failures = [check.activities_name_their_entity]
}

run "a_host_activity_with_spaces_inside_the_braces_warns" {
  command = plan

  variables {
    entity_queries = {
      one = { title = "One", content = "One", input_entity_type = "Host", query = "Heartbeat | where Computer == '{{ Host_HostName }}'" }
    }
  }

  expect_failures = [check.activities_name_their_entity]
}

run "an_azure_resource_activity_without_an_identifier_warns" {
  command = plan

  variables {
    entity_queries = {
      one = { title = "One", content = "One", input_entity_type = "AzureResource", query = "AzureActivity" }
    }
  }

  expect_failures = [check.activities_name_their_entity]
}

run "an_identifier_that_no_set_asks_for_warns" {
  command = plan

  variables {
    entity_queries = {
      one = {
        title                      = "One"
        content                    = "One"
        input_entity_type          = "Account"
        query                      = "SigninLogs | where UserPrincipalName =~ '{{Account_Name}}@{{Account_UPNSuffix}}'"
        required_input_fields_sets = [["Account_Name"]]
      }
    }
  }

  expect_failures = [check.activity_identifiers_are_asked_for]
}

run "an_unknown_identifier_in_a_query_warns" {
  command = plan

  variables {
    entity_queries = {
      one = { title = "One", content = "One", input_entity_type = "Account", query = "SigninLogs | where UserId == '{{Account_ObjectId}}'" }
    }
  }

  expect_failures = [check.activity_identifiers_are_known]
}

run "an_unknown_identifier_in_a_set_warns" {
  command = plan

  variables {
    entity_queries = {
      one = {
        title                      = "One"
        content                    = "One"
        input_entity_type          = "Host"
        query                      = "Heartbeat | where Computer == '{{Host_HostName}}'"
        required_input_fields_sets = [["Host_HostName", "Name"]]
      }
    }
  }

  expect_failures = [check.activity_identifiers_are_known]
}

# ---------------------------------------------------------------------------------------------
# What is refused
# ---------------------------------------------------------------------------------------------

run "rejects_a_workspace_id_that_is_not_a_workspace" {
  command = plan

  variables {
    workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-dev-001"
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

run "rejects_an_unknown_directory" {
  command = plan

  variables {
    entity_analytics = { entity_providers = ["EntraID"] }
  }

  expect_failures = [var.entity_analytics]
}

run "rejects_an_empty_list_of_directories" {
  command = plan

  variables {
    entity_analytics = { entity_providers = [] }
  }

  expect_failures = [var.entity_analytics]
}

run "rejects_a_directory_named_twice" {
  command = plan

  variables {
    entity_analytics = { entity_providers = ["ActiveDirectory", "ActiveDirectory"] }
  }

  expect_failures = [var.entity_analytics]
}

run "rejects_an_empty_list_of_tables" {
  command = plan

  variables {
    entity_analytics = { entity_providers = ["AzureActiveDirectory"] }
    ueba             = { data_sources = [] }
  }

  expect_failures = [var.ueba]
}

run "rejects_a_table_named_twice" {
  command = plan

  variables {
    entity_analytics = { entity_providers = ["AzureActiveDirectory"] }
    ueba             = { data_sources = ["SigninLogs", "SigninLogs"] }
  }

  expect_failures = [var.ueba]
}

run "rejects_an_empty_table_name" {
  command = plan

  variables {
    entity_analytics = { entity_providers = ["AzureActiveDirectory"] }
    ueba             = { data_sources = ["SigninLogs", null] }
  }

  expect_failures = [var.ueba]
}

run "accepts_every_entity_type_of_the_api" {
  command = plan

  variables {
    entity_queries = {
      for type in [
        "Account", "AzureResource", "CloudApplication", "DNS", "File", "FileHash", "Host", "HuntingBookmark", "IP",
        "IoTDevice", "MailCluster", "MailMessage", "Mailbox", "Malware", "Nic", "Process", "RegistryKey",
        "RegistryValue", "SecurityAlert", "SecurityGroup", "SubmissionMail", "URL",
        ] : type => {
        title             = type
        content           = type
        input_entity_type = type
        query             = lookup({ Account = "T | where A == '{{Account_Sid}}'", AzureResource = "T | where A == '{{AzureResource_ResourceId}}'", Host = "T | where A == '{{Host_AzureID}}'" }, type, "T")
      }
    }
  }
}

run "rejects_an_unknown_entity_type" {
  command = plan

  variables {
    entity_queries = {
      one = { title = "One", content = "One", input_entity_type = "User", query = "SigninLogs" }
    }
  }

  expect_failures = [var.entity_queries]
}

run "rejects_an_empty_title" {
  command = plan

  variables {
    entity_queries = {
      one = { title = " ", content = "One", input_entity_type = "Account", query = "SigninLogs | where UserId == '{{Account_AadUserId}}'" }
    }
  }

  expect_failures = [var.entity_queries]
}

run "rejects_content_that_is_null" {
  command = plan

  variables {
    entity_queries = {
      one = { title = "One", content = null, input_entity_type = "Account", query = "SigninLogs | where UserId == '{{Account_AadUserId}}'" }
    }
  }

  expect_failures = [var.entity_queries]
}

run "rejects_an_empty_query" {
  command = plan

  variables {
    entity_queries = {
      one = { title = "One", content = "One", input_entity_type = "IP", query = "" }
    }
  }

  expect_failures = [var.entity_queries]
}

run "rejects_an_empty_set" {
  command = plan

  variables {
    entity_queries = {
      one = {
        title                      = "One"
        content                    = "One"
        input_entity_type          = "Account"
        query                      = "SigninLogs | where UserId == '{{Account_AadUserId}}'"
        required_input_fields_sets = [["Account_AadUserId"], []]
      }
    }
  }

  expect_failures = [var.entity_queries]
}

run "rejects_an_empty_identifier_in_a_set" {
  command = plan

  variables {
    entity_queries = {
      one = {
        title                      = "One"
        content                    = "One"
        input_entity_type          = "IP"
        query                      = "SigninLogs"
        required_input_fields_sets = [["IP_Address", null]]
      }
    }
  }

  expect_failures = [var.entity_queries]
}

run "rejects_a_name_that_is_not_a_guid" {
  command = plan

  variables {
    entity_queries = {
      one = { title = "One", content = "One", input_entity_type = "Account", name = "failed/sign-ins", query = "SigninLogs | where UserId == '{{Account_AadUserId}}'" }
    }
  }

  expect_failures = [var.entity_queries]
}

run "rejects_two_activities_with_one_name" {
  command = plan

  variables {
    entity_queries = {
      one = { title = "One", content = "One", input_entity_type = "IP", query = "SigninLogs", name = "ABCDEF00-0000-0000-0000-000000000001" }
      two = { title = "Two", content = "Two", input_entity_type = "IP", query = "SigninLogs", name = "abcdef00-0000-0000-0000-000000000001" }
    }
  }

  expect_failures = [var.entity_queries]
}
