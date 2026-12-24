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

The two activities show the shape Sentinel wants: identifiers such as `{{Account_Name}}` in the query,
the same identifiers in `required_input_fields_sets`, and `TimeGenerated` in the result.

Run it with `just e2e complete`, which applies the stack then always destroys it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
