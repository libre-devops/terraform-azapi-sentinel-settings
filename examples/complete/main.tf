# Entity analytics, UEBA, EyesOn turned off, and three activities for the entity pages. Anomalies is left alone.
locals {
  location = lookup(var.regions, var.loc, "uksouth")
  rg_name  = "rg-${var.short}-${var.loc}-${terraform.workspace}-002"
  law_name = "log-${var.short}-${var.loc}-${terraform.workspace}-002"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
  additional_tags = { Application = "terraform-azapi-sentinel-settings" }
}

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 5.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

module "log_analytics" {
  source  = "libre-devops/log-analytics-workspace/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  log_analytics_workspaces = { (local.law_name) = {} }
}

module "sentinel" {
  source  = "libre-devops/sentinel/azurerm"
  version = "~> 5.0"

  workspace_id = module.log_analytics.workspace_ids[local.law_name]
}

module "sentinel_settings" {
  source = "../../"

  workspace_id           = module.log_analytics.workspace_ids[local.law_name]
  sentinel_onboarding_id = module.sentinel.onboarding_id

  entity_analytics = {
    entity_providers = ["AzureActiveDirectory"]
  }

  ueba = {
    data_sources = ["AuditLogs", "AzureActivity", "SecurityEvent", "SigninLogs"]
  }

  eyes_on_enabled = false

  # The second reads a table that the Microsoft Defender XDR connector fills. The last one is one of Microsoft's,
  # kept by creating it here.
  entity_queries = {
    failed-sign-ins = {
      title             = "Failed sign-ins"
      content           = "{{Count}} failed sign-ins from {{IPAddress}}: {{ResultDescription}}"
      description       = "Interactive sign-ins of this user that failed."
      input_entity_type = "Account"

      query = <<-KQL
        SigninLogs
        | where UserId =~ '{{Account_AadUserId}}'
        | where ResultType != "0"
        | project TimeGenerated, IPAddress, ResultDescription
      KQL

      required_input_fields_sets = [["Account_AadUserId"]]
    }

    process-creation = {
      title             = "Process creation"
      content           = "{{Count}} starts of {{FileName}} by {{AccountName}}"
      description       = "Processes started on this host."
      input_entity_type = "Host"
      entities_filter   = { Host_OsFamily = ["Windows"] }

      query = <<-KQL
        DeviceProcessEvents
        | where DeviceName =~ '{{Host_HostName}}.{{Host_DnsDomain}}'
        | project TimeGenerated, FileName, AccountName
      KQL

      required_input_fields_sets = [["Host_HostName", "Host_DnsDomain"]]
    }

    storage-keys-listed = {
      title             = "Storage account keys list (Preview)"
      content           = "The account {{Caller}} retrieved the keys of the storage account {{_ResourceId}} {{Count}} time(s)"
      input_entity_type = "AzureResource"
      template_name     = "a8b50062-f80e-4331-a247-de0e10d7b83f"

      query = <<-KQL
        AzureActivity
        | where OperationNameValue =~ "Microsoft.Storage/storageAccounts/listKeys/action"
        | where _ResourceId =~ '{{AzureResource_ResourceId}}'
        | project TimeGenerated, Caller, _ResourceId
      KQL

      required_input_fields_sets = [["AzureResource_ResourceId"]]
    }
  }
}
