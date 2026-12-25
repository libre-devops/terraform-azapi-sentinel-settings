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
