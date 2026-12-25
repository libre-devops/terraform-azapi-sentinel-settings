# A mock checks the configuration but does not plan as azapi does: it accepts a resource without a name, for one.
# The real provider plans these calls without signing in or sending anything, so the credentials are made up.
provider "azapi" {
  subscription_id = "00000000-0000-0000-0000-000000000000"
  tenant_id       = "00000000-0000-0000-0000-000000000000"
  client_id       = "00000000-0000-0000-0000-000000000000"
  client_secret   = "made-up"
  use_cli         = false
}

variables {
  workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-dev-001/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-dev-001"

  entity_analytics = { entity_providers = ["AzureActiveDirectory"] }
  ueba             = { data_sources = ["SigninLogs", "AuditLogs"] }
  eyes_on_enabled  = false
}

run "the_call_in_the_readme" {
  command = plan
}

run "everything_set" {
  command = plan

  variables {
    sentinel_onboarding_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-dev-001/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-dev-001/providers/Microsoft.SecurityInsights/onboardingStates/default"

    anomalies_enabled         = true
    entity_analytics          = { entity_providers = ["ActiveDirectory", "AzureActiveDirectory"] }
    resource_timeouts         = { create = "1m", delete = "2m", read = "3m", update = "4m" }
    retry_error_message_regex = ["TooManyRequests"]
    ueba                      = { data_sources = ["AuditLogs", "AzureActivity", "DeviceLogonEvents", "SecurityEvent", "SigninLogs"] }

    entity_queries = {
      least = {
        title             = "Failed sign-ins"
        content           = "{{Count}} failed sign-ins"
        input_entity_type = "Account"
        query             = "SigninLogs | where UserId == '{{Account_AadUserId}}' | project TimeGenerated"
      }

      most = {
        title                      = "Process creation"
        content                    = "{{Count}} starts of {{FileName}}"
        description                = "Processes started on this host."
        enabled                    = false
        entities_filter            = { Host_OsFamily = ["Windows"] }
        input_entity_type          = "Host"
        name                       = "00000000-0000-0000-0000-000000000001"
        query                      = "DeviceProcessEvents | where DeviceName =~ '{{Host_HostName}}.{{Host_DnsDomain}}' | project TimeGenerated, FileName"
        required_input_fields_sets = [["Host_HostName", "Host_DnsDomain"]]
        template_name              = "00000000-0000-0000-0000-000000000002"
      }
    }
  }
}
