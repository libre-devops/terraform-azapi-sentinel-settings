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

  # Custom activities on the entity page timeline. Every field these substitute appears in a
  # required input field set, which is what stops the activity rendering an empty substitution when
  # an entity happens to lack the field.
  entity_queries = {
    failed-sign-ins = {
      title             = "Failed sign-ins in the last 24 hours"
      content           = "{{Count}} failed sign-ins, most recent result {{ResultType}}"
      input_entity_type = "Account"
      description       = "Failed sign-ins for this account, so a password spray or a stuck service credential is visible on the timeline without leaving the entity page."

      query = <<-KQL
        SigninLogs
        | where TimeGenerated > ago(24h)
        | where UserPrincipalName =~ '{{Entity.Name}}'
        | where ResultType != 0
        | summarize Count = count(), ResultType = arg_max(TimeGenerated, ResultType) by UserPrincipalName
      KQL

      # One set, not two. It is tempting to add ["AadUserId"] as an alternative so the activity also
      # runs for an account resolved only by object id, but the query substitutes {{Entity.Name}},
      # and an account that matched through the AadUserId set need not carry Name. The activity
      # would run and quietly compare against an empty string. The module's check block flags
      # exactly this.
      required_input_fields_sets = [
        ["Name"],
      ]
    }

    process-creation = {
      title             = "Process creation in the last hour"
      content           = "{{Count}} processes created on {{Entity.HostName}}"
      input_entity_type = "Host"
      description       = "Recent process creation on this host, so an analyst can judge whether an alert sits in a burst of activity or on a quiet machine."

      query = <<-KQL
        DeviceProcessEvents
        | where TimeGenerated > ago(1h)
        | where DeviceName =~ '{{Entity.HostName}}'
        | summarize Count = count() by DeviceName
      KQL

      required_input_fields_sets = [
        ["HostName"],
      ]
    }
  }
}
