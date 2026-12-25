<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure Sentinel Settings

Microsoft Sentinel's entity analytics, UEBA, Anomalies and EyesOn settings as code, and your own
activities for its entity pages.

[![CI](https://github.com/libre-devops/terraform-azapi-sentinel-settings/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azapi-sentinel-settings/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azapi-sentinel-settings?sort=semver&label=release)](https://github.com/libre-devops/terraform-azapi-sentinel-settings/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azapi-sentinel-settings)](./LICENSE)

---

## Overview

The azurerm provider has none of this, so the module uses azapi. It changes only what you give it:

| Input | What it is for |
|-------|----------------|
| `entity_analytics` | Syncs users from Microsoft Entra ID, or from an on-premises Active Directory, to the `IdentityInfo` table |
| `ueba` | User and Entity Behaviour Analytics, on the tables you name |
| `anomalies_enabled` | Anomaly detection for the workspace. The single anomaly rules are in [terraform-azurerm-sentinel-alert-rule](https://github.com/libre-devops/terraform-azurerm-sentinel-alert-rule) |
| `eyes_on_enabled` | Sentinel's EyesOn setting |
| `entity_queries` | Your own activities on the timeline of entity pages |

The module creates and deletes the first two and the activities. Anomalies and EyesOn are switches,
because Sentinel turns both on by itself when it onboards a workspace:

| When | `entity_analytics`, `ueba`, an activity | `anomalies_enabled`, `eyes_on_enabled` |
|------|-----------------------------------------|----------------------------------------|
| You give it | Created. One that exists already has to be [imported](#taking-over-what-exists) | Turned on or off, whatever it is now |
| You change it | Updated in place. An activity whose `entities_filter` changes is deleted and created again, under the same GUID | Turned on or off |
| You take it out, or destroy the module | Deleted, which turns a setting off | Stays as it is |
| Somebody changes it in the portal | The next apply puts it back, except a filter added to or taken out of an activity's `entities_filter` | The next plan warns, and gives the command that puts it back |

## Usage

```hcl
module "sentinel_settings" {
  source  = "libre-devops/sentinel-settings/azapi"
  version = "~> 5.0"

  workspace_id = module.log_analytics.workspace_ids["log-ldo-uks-prd-001"]

  entity_analytics = {
    entity_providers = ["AzureActiveDirectory"]
  }

  ueba = {
    data_sources = ["SigninLogs", "AuditLogs"]
  }

  eyes_on_enabled = false
}
```

When the same run onboards the workspace, give the id of the onboarding as well, such as
`sentinel_onboarding_id = module.sentinel.onboarding_id`. Everything here then waits for it.

## Before you use it

- **Permissions.** Contributor on the workspace's resource group, or Microsoft Sentinel Contributor on
  the workspace with Log Analytics Contributor on the resource group. Entity analytics and UEBA also
  need [Security Administrator in Microsoft Entra ID](https://learn.microsoft.com/en-us/azure/sentinel/enable-entity-behavior-analytics#prerequisites),
  or equivalent permissions, and a workspace without resource locks. Owner of the subscription is not
  enough.
- **Cost.** Entity analytics and UEBA write to tables that are billed. Entity analytics
  [syncs the whole directory every 14 days](https://learn.microsoft.com/en-us/azure/sentinel/ueba-reference),
  and each changed user in between.
- **EyesOn is on** until somebody turns it off, and leaving `eyes_on_enabled` out leaves it on. Microsoft
  does not document what it permits. It may be the portal's "How do we use your data?", which a
  [third-party page](https://securitydocs.pages.dev/Sentinel/Configuration/settings) describes as letting
  Microsoft's engineers use the workspace's data to tune their models, with a way to opt out.
- **A new workspace.** Sentinel may turn Anomalies or EyesOn on after the module has turned it off in the
  same run. Plan once more: a warning then gives the command that turns it off again.

## Activities

Once a workspace has one custom activity, its entity pages
[show only custom activities](https://learn.microsoft.com/en-us/azure/sentinel/customize-entity-activities).
To keep one of Microsoft's, create it here from its template.
[`Get-AzSentinelEntityQueryTemplate`](https://learn.microsoft.com/en-us/powershell/module/az.securityinsights/get-azsentinelentityquerytemplate)
lists the templates, and [`examples/complete`](./examples/complete) has one of them.

For accounts, hosts and Azure resources, the module warns about a query without an identifier of its
entity, and about an identifier that Microsoft does not list. For every activity it warns about an identifier
that none of the `required_input_fields_sets` asks for.

A plan does not show a filter that somebody added to an activity, or took out of it, in the portal. This puts
the activity back as it is here:

```bash
terraform apply -replace='module.sentinel_settings.azapi_resource.entity_queries["failed-sign-ins"]'
```

## Taking over what exists

A setting or an activity that exists already stops the apply with `Resource already exists`. Add an
`import` block for it:

```hcl
import {
  to = module.sentinel_settings.azapi_resource.entity_analytics[0]
  id = "<workspace id>/providers/Microsoft.SecurityInsights/settings/EntityAnalytics"
}

import {
  to = module.sentinel_settings.azapi_resource.ueba[0]
  id = "<workspace id>/providers/Microsoft.SecurityInsights/settings/Ueba"
}

# The activity in entity_queries needs the same GUID as its name.
import {
  to = module.sentinel_settings.azapi_resource.entity_queries["failed-sign-ins"]
  id = "<workspace id>/providers/Microsoft.SecurityInsights/entityQueries/<GUID>"
}
```

Read the plan before you apply it. It has what is there now under `azapi_resource`, and what the apply writes
under `azapi_update_resource`. A directory or a table that is only in the first gets switched off.

[`Get-AzSentinelEntityQuery -Kind Activity`](https://learn.microsoft.com/en-us/powershell/module/az.securityinsights/get-azsentinelentityquery)
lists the activities with their GUIDs. To give an activity with a `name` of its own another map key later, add
a `moved` block for it. Anomalies and EyesOn need no import.

## API version

Sentinel's API has these settings and activities in preview versions only. For a version that your
azapi provider does not know yet, set `schema_validation_enabled = false` with it.

azapi reads a setting or an activity with the version it was created with, also after you change
`api_version`. Once Microsoft retires that version, every plan fails. Then set `api_version` to one that
works, take what was made with the old one out of the state, and
[import it](#taking-over-what-exists) again with `?api-version=<your api_version>` at the end of its id. That
changes nothing in Sentinel. Each one is in the state twice, and both have to go:

```bash
terraform state rm 'module.sentinel_settings.azapi_resource.ueba[0]' 'module.sentinel_settings.azapi_update_resource.setting["Ueba"]'
terraform state rm 'module.sentinel_settings.azapi_resource.entity_queries["failed-sign-ins"]' 'module.sentinel_settings.azapi_update_resource.entity_query["failed-sign-ins"]'
```

## Examples

- [`examples/minimal`](./examples/minimal) - a new workspace with Sentinel, and entity analytics.
- [`examples/complete`](./examples/complete) - entity analytics, UEBA, EyesOn turned off, and an activity
  for each of accounts, hosts and Azure resources.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just` or `uv tool install rust-just`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, and `just docs` (the
plan/apply/destroy recipes mirror the action, including the storage firewall dance; `just e2e`
applies an example then always destroys it, defaulting to `minimal`, so nothing is left running).
Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in a table
here so the reason is auditable.

There are currently **no exceptions**: the module and its examples scan clean.

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here recording the reason. Both the file and
the table are reviewed in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.
