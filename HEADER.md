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
