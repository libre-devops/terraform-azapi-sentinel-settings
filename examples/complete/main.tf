# Complete call: every setting kind, plus two custom entity activities. It composes the whole
# supporting stack so it is genuinely runnable: a Sentinel-onboarded workspace, then the settings.
# Applied then destroyed in one CI run.
#
# COST: UEBA writes to the BehaviorAnalytics and IdentityInfo tables, so enabling it changes
# ingestion volume on a workspace that has data flowing. On the empty workspace this example
# creates, that is nil; on a real one it is a cost decision, not only a detection one.
#
# GOVERNANCE: eyes_on_enabled permits Microsoft engineers to access workspace data when
# investigating a support case. It is enabled here to exercise the input. In a regulated estate it
# should be a deliberate, recorded decision rather than a default copied out of an example.
locals {
  location = lookup(var.regions, var.loc, "uksouth")
  rg_name  = "rg-${var.short}-${var.loc}-${terraform.workspace}-001"
  law_name = "log-${var.short}-${var.loc}-${terraform.workspace}-001"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "craig@craigthacker.dev"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
}

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 4.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

module "law" {
  source  = "libre-devops/log-analytics-workspace/azurerm"
  version = "~> 4.0"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  log_analytics_workspaces = {
    (local.law_name) = {
      onboard_to_sentinel = true
    }
  }
}

module "sentinel_settings" {
  source = "../../"

  workspace_id           = module.law.workspace_ids[local.law_name]
  sentinel_onboarding_id = module.law.sentinel_onboarding_ids[local.law_name]

  entity_analytics = {
    entity_providers = ["AzureActiveDirectory"]
  }

  ueba = {
    data_sources = ["SigninLogs", "AuditLogs", "AzureActivity", "SecurityEvent"]
  }

  anomalies_enabled = true
  eyes_on_enabled   = true

  # Two activities for the timeline of an entity page, one for users and one for hosts. A query names its
  # entity by identifiers such as {{Account_Name}}, and TimeGenerated has to be in the result.
  entity_queries = {
    failed-sign-ins = {
      title             = "Failed sign-ins"
      content           = "{{Count}} failed sign-ins from {{IPAddress}}: {{ResultDescription}}"
      input_entity_type = "Account"
      description       = "Failed sign-ins for this account, so a password spray or a stuck service credential is visible on the timeline without leaving the entity page."

      query = <<-KQL
        SigninLogs
        | where UserPrincipalName =~ '{{Account_Name}}@{{Account_UPNSuffix}}'
        | where ResultType != "0"
        | project TimeGenerated, UserPrincipalName, IPAddress, AppDisplayName, ResultType, ResultDescription
      KQL

      # Both, because the query puts the sign-in name together from the two. An account that Sentinel only
      # knows by its object id has neither, and the activity does not run for it.
      required_input_fields_sets = [
        ["Account_Name", "Account_UPNSuffix"],
      ]
    }

    process-creation = {
      title             = "Process creation"
      content           = "{{Count}} starts of {{FileName}} by {{AccountName}}"
      input_entity_type = "Host"
      description       = "Process creation on this host, so an analyst can judge whether an alert sits in a burst of activity or on a quiet machine."

      query = <<-KQL
        DeviceProcessEvents
        | where DeviceName =~ '{{Host_HostName}}.{{Host_DnsDomain}}'
        | project TimeGenerated, DeviceName, FileName, AccountName
      KQL

      required_input_fields_sets = [
        ["Host_HostName", "Host_DnsDomain"],
      ]
    }
  }
}
