<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

Every setting kind plus two custom entity activities, with the Sentinel-onboarded workspace they
hang off, so the whole thing applies and destroys in one run.

**Cost:** UEBA writes to the `BehaviorAnalytics` and `IdentityInfo` tables, so enabling it changes
ingestion volume on a workspace that has data flowing. On the empty workspace this example creates
that is nil; on a real one it is a cost decision as well as a detection one.

**Governance:** `eyes_on_enabled` permits Microsoft engineers to access workspace data when
investigating a support case. It is enabled here to exercise the input. In a regulated estate it
should be a deliberate, recorded decision rather than a default copied out of an example.

Note the single `required_input_fields_sets` entry on the failed sign-ins activity, and the comment
explaining why a tempting second alternative would be a latent bug.

Run it with `just e2e complete`, which applies the stack then always destroys it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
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
```

## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.9.0, < 2.0.0 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | >= 2.0.0, < 3.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 4.0.0, < 5.0.0 |

## Providers

No providers.

## Modules

| Name | Source | Version |
|------|--------|---------|
| <a name="module_law"></a> [law](#module\_law) | libre-devops/log-analytics-workspace/azurerm | ~> 4.0 |
| <a name="module_rg"></a> [rg](#module\_rg) | libre-devops/rg/azurerm | ~> 4.0 |
| <a name="module_sentinel_settings"></a> [sentinel\_settings](#module\_sentinel\_settings) | ../../ | n/a |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/azurerm | ~> 4.0 |

## Resources

No resources.

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short Azure region code used in resource names (for example uks). | `string` | `"uks"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to Azure region slugs. | `map(string)` | <pre>{<br/>  "eus": "eastus",<br/>  "euw": "westeurope",<br/>  "uks": "uksouth",<br/>  "ukw": "ukwest"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_anomalies_id"></a> [anomalies\_id](#output\_anomalies\_id) | Resource id of the Anomalies setting. |
| <a name="output_enabled_settings"></a> [enabled\_settings](#output\_enabled\_settings) | The settings kinds enabled by this example, sorted. The line worth reviewing in a pull request, because each is a workspace-wide behaviour change. |
| <a name="output_entity_analytics_id"></a> [entity\_analytics\_id](#output\_entity\_analytics\_id) | Resource id of the entity analytics setting. |
| <a name="output_entity_analytics_providers"></a> [entity\_analytics\_providers](#output\_entity\_analytics\_providers) | The identity providers synced into IdentityInfo. |
| <a name="output_entity_query_ids"></a> [entity\_query\_ids](#output\_entity\_query\_ids) | Map of the caller's handle to the entity query resource id. |
| <a name="output_entity_query_names"></a> [entity\_query\_names](#output\_entity\_query\_names) | Map of the caller's handle to the deployed GUID name, needed to import or cross-reference an activity. |
| <a name="output_eyes_on_id"></a> [eyes\_on\_id](#output\_eyes\_on\_id) | Resource id of the EyesOn setting. |
| <a name="output_ueba_data_sources"></a> [ueba\_data\_sources](#output\_ueba\_data\_sources) | The data sources UEBA enriches. |
| <a name="output_ueba_id"></a> [ueba\_id](#output\_ueba\_id) | Resource id of the UEBA setting. |
<!-- END_TF_DOCS -->
