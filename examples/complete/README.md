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

A new Log Analytics workspace with Sentinel, entity analytics, UEBA, EyesOn turned off, and three activities.
Anomalies is left alone, so it stays as Sentinel sets it. The environment comes from the Terraform workspace
(`terraform.workspace`), not a variable.

- **Permissions:** the identity that applies it needs Security Administrator in Microsoft Entra ID, or
  equivalent permissions. Owner of the subscription is not enough.
- **Cost:** Sentinel writes the whole directory to the `IdentityInfo` table, and UEBA writes to tables of its
  own. All of them are billed.
- **Activities:** once a workspace has one custom activity, its entity pages show only custom activities. The
  last one here is one of Microsoft's, created from its template to keep it. The one for hosts reads
  `DeviceProcessEvents`, which stays empty without the Microsoft Defender XDR connector.

Run it with `just e2e complete`, which applies the stack then always destroys it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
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
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | >= 2.12.0, < 3.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |

## Providers

No providers.

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_log_analytics"></a> [log\_analytics](#module\_log\_analytics) | libre-devops/log-analytics-workspace/azurerm | ~> 5.0 |
| <a name="module_rg"></a> [rg](#module\_rg) | libre-devops/rg/azurerm | ~> 5.0 |
| <a name="module_sentinel"></a> [sentinel](#module\_sentinel) | libre-devops/sentinel/azurerm | ~> 5.0 |
| <a name="module_sentinel_settings"></a> [sentinel\_settings](#module\_sentinel\_settings) | ../../ | n/a |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/azurerm | ~> 4.0 |

## Resources

No resources.

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short Azure region code used in resource names (for example uks). | `string` | `"uks"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to Azure region slugs. | `map(string)` | <pre>{<br/>  "eus": "eastus",<br/>  "euw": "westeurope",<br/>  "uks": "uksouth",<br/>  "ukw": "ukwest"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_disabled_settings"></a> [disabled\_settings](#output\_disabled\_settings) | The settings this example turns off. |
| <a name="output_enabled_settings"></a> [enabled\_settings](#output\_enabled\_settings) | The settings this example turns on. |
| <a name="output_entity_analytics_id"></a> [entity\_analytics\_id](#output\_entity\_analytics\_id) | Resource id of the entity analytics setting. |
| <a name="output_entity_analytics_providers"></a> [entity\_analytics\_providers](#output\_entity\_analytics\_providers) | The directories entity analytics syncs users from. |
| <a name="output_entity_query_ids"></a> [entity\_query\_ids](#output\_entity\_query\_ids) | Map of activity key to resource id. |
| <a name="output_entity_query_names"></a> [entity\_query\_names](#output\_entity\_query\_names) | Map of activity key to its name in Sentinel, a GUID. |
| <a name="output_ueba_data_sources"></a> [ueba\_data\_sources](#output\_ueba\_data\_sources) | The tables UEBA reads. |
| <a name="output_ueba_id"></a> [ueba\_id](#output\_ueba\_id) | Resource id of the UEBA setting. |
<!-- END_TF_DOCS -->
