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

Microsoft Sentinel's workspace settings and entity page content as code: UEBA, entity analytics,
anomalies, EyesOn, and custom entity activities, over azapi.

[![CI](https://github.com/libre-devops/terraform-azapi-sentinel-settings/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azapi-sentinel-settings/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azapi-sentinel-settings?sort=semver&label=release)](https://github.com/libre-devops/terraform-azapi-sentinel-settings/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azapi-sentinel-settings)](./LICENSE)

---

## Overview

These are the Sentinel toggles that every estate sets by hand in the portal, because no Terraform
provider exposes them: `Microsoft.SecurityInsights/settings` and `entityQueries` are absent from the
AzureRM provider entirely, and absent from every stable API version to date. They are also the
settings nobody can later account for, because nothing recorded who turned them on.

- **Four settings kinds, each a workspace singleton.** `Ueba`, `EntityAnalytics`, `Anomalies` and
  `EyesOn`. Each resource's name IS its kind, so a duplicate is impossible by construction. The
  `enabled_settings` output lists what is on, which is the line worth reviewing in a pull request
  because each is a workspace-wide behaviour change.
- **Presence is the toggle, and that has a consequence.** A PUT enables a setting and a DELETE
  disables it; `isEnabled` is read only. So setting `anomalies_enabled = false` does not turn
  anything off unless this module turned it on, because Terraform only deletes what it created. To
  take over a setting enabled by hand, enable it here once so the module owns it, then set it to
  false.
- **Custom entity activities.** `entity_queries` creates the queries an analyst sees on the timeline
  of an entity page when they pivot onto a user or a host, which is where a triage decision
  actually gets made. Only the `Activity` kind is creatable; Expansion and Insight queries are
  Microsoft supplied templates and read only.
- **Stable names without a random provider.** Entity queries are GUID-named in the portal. Here the
  map key stays the readable handle and the deployed name derives from it with `uuidv5`, so it is
  stable across plans and applies, and overridable per query when adopting an activity that already
  exists.
- **Two quiet mistakes are caught at plan.** Sentinel ties an activity to its user or host through
  identifiers in the query, such as `{{Account_Name}}`, and `required_input_fields_sets` says which
  of them an entity must have. A `check` block warns about a query that names no identifier, and
  about one that uses an identifier no set asks for.

### Preview API, deliberately

`api_version` defaults to `2025-10-01-preview`. Both resource types are preview only: neither
appears in any stable version, including `2025-09-01`, so there is no stable version to pin instead.
The version is a variable, so a consumer is never pinned to this module's release cadence.

### What the identity needs

Contributor on the workspace's resource group, or Microsoft Sentinel Contributor on the workspace with
Log Analytics Contributor on the resource group. UEBA also needs the Security Administrator role in
Microsoft Entra ID, or equivalent permissions, and a workspace without resource locks. Microsoft lists
this under [enable UEBA](https://learn.microsoft.com/en-us/azure/sentinel/enable-entity-behavior-analytics).

### What is deliberately not here

- **`securityMLAnalyticsSettings`** (built-in anomaly rules and their observation tuning) is already
  covered by [`terraform-azurerm-sentinel-alert-rule`](https://github.com/libre-devops/terraform-azurerm-sentinel-alert-rule)
  through `azurerm_sentinel_alert_rule_anomaly_built_in` and `_duplicate`. The `anomalies_enabled`
  input here is only the workspace level switch, not the per-rule surface.
- **Incident tasks** are a child of an incident, which is a runtime object with a lifetime measured
  in days. They are created by an automation rule or a playbook, not declared as infrastructure.

## Usage

```hcl
module "sentinel_settings" {
  source  = "libre-devops/sentinel-settings/azapi"
  version = "~> 1.0"

  workspace_id           = module.law.workspace_ids["log-ldo-uks-prd-001"]
  sentinel_onboarding_id = module.law.sentinel_onboarding_ids["log-ldo-uks-prd-001"]

  entity_analytics = {
    entity_providers = ["AzureActiveDirectory"]
  }

  ueba = {
    data_sources = ["SigninLogs", "AuditLogs", "SecurityEvent"]
  }

  anomalies_enabled = true
}
```

Pass `sentinel_onboarding_id` on a workspace this run also onboards. It threads a graph edge rather
than data, so every setting waits for onboarding to complete; without it the first call races the
onboarding and answers `400 not-onboarded`.

## Examples

- [`examples/minimal`](./examples/minimal) - a Sentinel-onboarded workspace and entity analytics,
  the cheapest of the four settings to turn on and off.
- [`examples/complete`](./examples/complete) - every setting kind plus two custom entity activities,
  applying and destroying in one run.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `sentinel_eyes_on_left_out` | `azapi_resource` | Leave the EyesOn setting out (`eyes_on_enabled` = false in the Libre DevOps module), so that Terraform does not give Microsoft engineers access to the workspace's data. Ignore this if your organisation has agreed to that access. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just plan`, `just apply`, `just destroy`, `just e2e`, `just test`, `just policy` (the Terraform
policies and their tests; needs tfpolicy), and `just docs` (the plan/apply/destroy recipes mirror
the action, including the storage firewall dance; `just e2e` applies an example then always
destroys it, defaulting to `minimal`, so nothing is left running). Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

The test suite is plan-time and offline: `terraform init -backend=false && terraform test` needs no
credentials.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Where the finding is out of this module's
scope, point the justification at the Libre DevOps module that does address it (for example the
private-endpoint module). Both the file and this table are reviewed in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.9.0, < 2.0.0 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | >= 2.0.0, < 3.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azapi"></a> [azapi](#provider\_azapi) | >= 2.0.0, < 3.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azapi_resource.anomalies](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/resource) | resource |
| [azapi_resource.entity_analytics](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/resource) | resource |
| [azapi_resource.entity_queries](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/resource) | resource |
| [azapi_resource.eyes_on](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/resource) | resource |
| [azapi_resource.ueba](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/resource) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_anomalies_enabled"></a> [anomalies\_enabled](#input\_anomalies\_enabled) | Whether the Anomalies setting is enabled. This is the workspace level switch for Sentinel's<br/>built-in anomaly detection; the individual anomaly rules and their observation tuning belong to<br/>the sentinel-alert-rule module, not here.<br/><br/>The setting carries no writable properties: it exists or it does not. See the note above about<br/>false not disabling something this module never enabled. | `bool` | `false` | no |
| <a name="input_api_version"></a> [api\_version](#input\_api\_version) | API version for Microsoft.SecurityInsights/settings and entityQueries.<br/><br/>Both are PREVIEW ONLY. They are absent from every stable version to date, including 2025-09-01,<br/>so there is no stable version to pin instead and a preview version is not a shortcut here.<br/>Variablised so consumers are never pinned to this module's release cadence. | `string` | `"2025-10-01-preview"` | no |
| <a name="input_entity_analytics"></a> [entity\_analytics](#input\_entity\_analytics) | Entity analytics, or null to leave it unmanaged. entity\_providers are the identity directories<br/>synced into the IdentityInfo table, which is what gives an entity page its context.<br/><br/>AzureActiveDirectory syncs Entra ID. ActiveDirectory syncs on-premises AD, and needs Defender<br/>for Identity connected; naming it without that connection yields an empty sync rather than an<br/>error.<br/><br/>This is the setting UEBA depends on for identity enrichment, so enabling ueba without it is<br/>usually a half-configuration. | <pre>object({<br/>    entity_providers = list(string)<br/>  })</pre> | `null` | no |
| <a name="input_entity_queries"></a> [entity\_queries](#input\_entity\_queries) | Custom activities, keyed by a handle of your choice. Each is a query that adds rows to the<br/>timeline of a user's or host's entity page, which is where an analyst decides what an alert<br/>means, and is otherwise set up by hand in every workspace.<br/><br/>Only the Activity kind can be created. Expansion and Insight queries are Microsoft's own<br/>templates and are read only.<br/><br/>input\_entity\_type is Account or Host. The API lists more types, but Microsoft documents custom<br/>activities for users and hosts only.<br/><br/>query names the entity by its identifiers, and Sentinel needs at least one:<br/>  Account  {{Account\_Sid}}, {{Account\_AadUserId}}, or {{Account\_Name}} together with<br/>           {{Account\_NTDomain}} or {{Account\_UPNSuffix}}<br/>  Host     {{Host\_AzureID}}, {{Host\_OMSAgentID}}, or {{Host\_HostName}} or {{Host\_NetBiosName}}<br/>           together with {{Host\_NTDomain}} or {{Host\_DnsDomain}}<br/>The result needs TimeGenerated, which places a row on the timeline, and can have up to 10<br/>columns.<br/><br/>required\_input\_fields\_sets says which identifiers an entity needs for the activity to run. The<br/>sets are alternatives: [["Account\_Name", "Account\_UPNSuffix"], ["Account\_AadUserId"]] is met by<br/>an account with either. Put every identifier the query uses in one of them. With more than one<br/>set, join the comparisons in the query with or, because an entity that meets one set may lack<br/>what the others ask for. Check blocks warn about a query without an identifier and about an<br/>identifier that no set asks for.<br/><br/>content is the line on the timeline. It can name the columns of the result, such as<br/>{{IPAddress}}, and {{Count}}, which turns rows with the same values into one line.<br/><br/>name overrides the generated resource name, which is otherwise derived deterministically from<br/>the map key. Set it only when adopting an activity that already exists. | <pre>map(object({<br/>    title             = string<br/>    content           = string<br/>    query             = string<br/>    input_entity_type = string<br/><br/>    required_input_fields_sets = list(list(string))<br/><br/>    description     = optional(string)<br/>    entities_filter = optional(map(list(string)))<br/>    enabled         = optional(bool, true)<br/>    name            = optional(string)<br/>  }))</pre> | `{}` | no |
| <a name="input_eyes_on_enabled"></a> [eyes\_on\_enabled](#input\_eyes\_on\_enabled) | Whether the EyesOn setting is enabled. EyesOn permits Microsoft engineers to access workspace<br/>data when investigating a support case or improving detections.<br/><br/>This is a data governance decision rather than a detection one, so it is off by default and<br/>should be a deliberate, recorded choice in any regulated estate. | `bool` | `false` | no |
| <a name="input_resource_timeouts"></a> [resource\_timeouts](#input\_resource\_timeouts) | Per-operation timeouts applied to every resource this module creates. | <pre>object({<br/>    create = optional(string, "30m")<br/>    read   = optional(string, "5m")<br/>    update = optional(string, "30m")<br/>    delete = optional(string, "30m")<br/>  })</pre> | `{}` | no |
| <a name="input_retry_error_message_regex"></a> [retry\_error\_message\_regex](#input\_retry\_error\_message\_regex) | Optional azapi retry: a list of regexes matched against error messages that should be retried (Sentinel occasionally answers a transient conflict while workspace onboarding settles). | `list(string)` | `null` | no |
| <a name="input_schema_validation_enabled"></a> [schema\_validation\_enabled](#input\_schema\_validation\_enabled) | azapi's embedded schema validation. Left on, plans catch typos early; the embedded schema can lag a brand-new api\_version, so turn it off if a plan rejects a property the live API accepts. | `bool` | `true` | no |
| <a name="input_sentinel_onboarding_id"></a> [sentinel\_onboarding\_id](#input\_sentinel\_onboarding\_id) | Optional: the id of the workspace's Sentinel onboarding state resource (the sentinel module's onboarding\_id, or the log-analytics-workspace module's sentinel\_onboarding\_ids output). Passing it makes every setting wait for onboarding to complete, closing the race where a freshly onboarded workspace answers 400 not-onboarded to the first call. Omit for a workspace that is already onboarded. | `string` | `null` | no |
| <a name="input_ueba"></a> [ueba](#input\_ueba) | User and Entity Behaviour Analytics, or null to leave it unmanaged.<br/><br/>data\_sources are the tables UEBA enriches. Each one has to actually be flowing into the<br/>workspace: naming a table with no connector behind it is accepted by the API and simply<br/>produces no behavioural data, which looks identical to UEBA not working.<br/><br/>UEBA itself costs nothing extra, but it writes to tables of its own, such as BehaviorAnalytics<br/>and IdentityInfo, which are billed like any other. The sign-in logs it reads need Entra ID P1 or<br/>P2 before they can be sent to the workspace. | <pre>object({<br/>    data_sources = list(string)<br/>  })</pre> | `null` | no |
| <a name="input_workspace_id"></a> [workspace\_id](#input\_workspace\_id) | Resource id of the Sentinel-onboarded Log Analytics workspace the settings live under (the azapi parent\_id). | `string` | n/a | yes |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_anomalies_id"></a> [anomalies\_id](#output\_anomalies\_id) | Resource id of the Anomalies setting, or null when it is not enabled by this module. |
| <a name="output_enabled_settings"></a> [enabled\_settings](#output\_enabled\_settings) | The settings kinds this module currently has enabled, sorted. This is the line worth reviewing in a pull request, because each of these is a workspace-wide behaviour change. |
| <a name="output_entity_analytics_id"></a> [entity\_analytics\_id](#output\_entity\_analytics\_id) | Resource id of the entity analytics setting, or null when unmanaged. |
| <a name="output_entity_analytics_providers"></a> [entity\_analytics\_providers](#output\_entity\_analytics\_providers) | The identity providers synced into IdentityInfo, or an empty list when unmanaged. |
| <a name="output_entity_queries"></a> [entity\_queries](#output\_entity\_queries) | The full entity query objects, keyed by the caller's handle. |
| <a name="output_entity_query_ids"></a> [entity\_query\_ids](#output\_entity\_query\_ids) | Map of the caller's handle to the entity query resource id. |
| <a name="output_entity_query_names"></a> [entity\_query\_names](#output\_entity\_query\_names) | Map of the caller's handle to the deployed resource name, which is a GUID derived from the handle unless overridden. Needed to import or cross-reference an activity. |
| <a name="output_eyes_on_id"></a> [eyes\_on\_id](#output\_eyes\_on\_id) | Resource id of the EyesOn setting, or null when it is not enabled by this module. |
| <a name="output_ueba_data_sources"></a> [ueba\_data\_sources](#output\_ueba\_data\_sources) | The data sources UEBA enriches, or an empty list when unmanaged. Useful as the input to a check that a connector exists for each one. |
| <a name="output_ueba_id"></a> [ueba\_id](#output\_ueba\_id) | Resource id of the UEBA setting, or null when unmanaged. |
<!-- END_TF_DOCS -->
