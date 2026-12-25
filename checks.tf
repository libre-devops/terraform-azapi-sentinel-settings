# check blocks warn after a plan or an apply and never stop it.

locals {
  # A setting that is not there is off. A test that mocks the provider gets an id without a slash, and no warning.
  switches_not_as_asked = [
    for kind, setting in data.azapi_resource.switch :
    kind if startswith(setting.id, "/") && try(setting.exists && setting.output.on == true, false) != local.switches[kind]
  ]

  unknown_data_sources = var.ueba == null ? [] : setsubtract(var.ueba.data_sources, [
    "AADManagedIdentitySignInLogs", "AADServicePrincipalSignInLogs", "AuditLogs", "AWSCloudTrail", "AWSGuardDuty",
    "AzureActivity", "CommonSecurityLog", "DeviceLogonEvents", "GCPAuditLogs", "Okta_CL", "OktaV2_CL",
    "SecurityEvent", "SigninLogs",
  ])

  # The identifiers Microsoft documents for accounts and hosts, and the one its own activities for Azure
  # resources use: https://learn.microsoft.com/en-us/azure/sentinel/customize-entity-activities
  known_identifiers = {
    Account       = ["Account_AadUserId", "Account_Name", "Account_NTDomain", "Account_Sid", "Account_UPNSuffix"]
    AzureResource = ["AzureResource_ResourceId"]
    Host          = ["Host_AzureID", "Host_DnsDomain", "Host_HostName", "Host_NetBiosName", "Host_NTDomain", "Host_OMSAgentID"]
  }

  # For each activity: the identifiers its query uses, such as Account_Name in '{{Account_Name}}', and those its
  # sets ask for.
  used_identifiers  = { for key, query in var.entity_queries : key => distinct(flatten(regexall("\\{\\{(\\w+)\\}\\}", query.query))) }
  asked_identifiers = { for key, query in var.entity_queries : key => distinct(flatten(query.required_input_fields_sets)) }

  activities_without_identifier = [
    for key, query in var.entity_queries : key if can(local.known_identifiers[query.input_entity_type]) && length(local.used_identifiers[key]) == 0
  ]

  # An activity without sets says that its query copes with any missing identifier.
  unasked_identifiers = {
    for key, asked in local.asked_identifiers : key => length(asked) == 0 ? [] : setsubtract(local.used_identifiers[key], asked)
  }

  unknown_identifiers = {
    for key, query in var.entity_queries :
    key => try(setsubtract(concat(local.used_identifiers[key], local.asked_identifiers[key]), local.known_identifiers[query.input_entity_type]), [])
  }
}

check "switches_are_as_asked" {
  assert {
    condition     = (!terraform.applying && contains(terraform_data.first_plan[*].input, plantimestamp())) || length(local.switches_not_as_asked) == 0
    error_message = <<-EOT
      Sentinel or somebody else changed a setting: ${join(", ", [for kind in local.switches_not_as_asked : "${kind} is ${local.switches[kind] ? "off" : "on"}"])}. To set it as this configuration asks, run this with the name of your module block:
      ${join("\n", [for kind in local.switches_not_as_asked : "  terraform apply -replace='module.<name>.azapi_resource_action.switch[\"${kind}\"]'"])}
    EOT
  }
}

check "ueba_has_entity_analytics" {
  assert {
    condition     = var.ueba == null || var.entity_analytics != null
    error_message = "ueba is given without entity_analytics, so nothing here syncs the users UEBA works on. Set entity_analytics, unless the workspace has it already."
  }
}

check "ueba_data_sources_are_known" {
  assert {
    condition     = length(local.unknown_data_sources) == 0
    error_message = "ueba.data_sources names tables that Microsoft does not list for UEBA: ${join(", ", local.unknown_data_sources)}. Check the spelling against https://learn.microsoft.com/en-us/azure/sentinel/ueba-reference. SecurityEvent stands for the WindowsEvent table as well."
  }
}

check "activities_name_their_entity" {
  assert {
    condition     = length(local.activities_without_identifier) == 0
    error_message = "The query of these activities has no identifier of its entity, and Sentinel needs at least one: ${join(", ", local.activities_without_identifier)}. Compare with a strong one, such as {{Account_AadUserId}}, {{Host_AzureID}} or {{AzureResource_ResourceId}}, without spaces inside the braces."
  }
}

check "activity_identifiers_are_asked_for" {
  assert {
    condition     = length(flatten(values(local.unasked_identifiers))) == 0
    error_message = "These activities also run for entities without an identifier that their query uses: ${join("; ", [for key, identifiers in local.unasked_identifiers : "${key} (${join(", ", identifiers)})" if length(identifiers) > 0])}. Add it to one of the required_input_fields_sets, unless the query copes without it."
  }
}

check "activity_identifiers_are_known" {
  assert {
    condition     = length(flatten(values(local.unknown_identifiers))) == 0
    error_message = "These activities use identifiers that Microsoft does not list for their input_entity_type: ${join("; ", [for key, identifiers in local.unknown_identifiers : "${key} (${join(", ", identifiers)})" if length(identifiers) > 0])}. Check the spelling against https://learn.microsoft.com/en-us/azure/sentinel/customize-entity-activities, or use {{AzureResource_ResourceId}} for an Azure resource."
  }
}
