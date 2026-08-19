# Minimal call: entity analytics syncing Entra ID, and nothing else. It composes the whole
# supporting stack so it is genuinely runnable: a Sentinel-onboarded workspace, then the setting.
# Applied then destroyed in one CI run.
#
# Entity analytics is the one chosen here because it is the cheapest of the four to turn on and off:
# it starts an identity sync into IdentityInfo rather than changing ingestion volume the way UEBA
# does, and it is the setting the others build on.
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

  workspace_id = module.law.workspace_ids[local.law_name]

  # Threads the onboarding dependency: without it the settings race Sentinel onboarding and the
  # first read answers 400 not-onboarded.
  sentinel_onboarding_id = module.law.sentinel_onboarding_ids[local.law_name]

  entity_analytics = {
    entity_providers = ["AzureActiveDirectory"]
  }
}
