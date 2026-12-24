# This module's default of leaving the EyesOn setting out. In an HCP Terraform or Terraform Enterprise
# policy set it checks every Microsoft.SecurityInsights/settings written with azapi_resource in a plan.
# If EyesOn is already on in the workspace without Terraform, no plan shows it and this does not see it.
policy {
  required_providers {
    azapi = {
      source  = "Azure/azapi"
      version = ">= 2.0.0, < 3.0.0"
    }
  }
}

resource_policy "azapi_resource" "sentinel_eyes_on_left_out" {
  enforcement_level = "advisory"

  # Azure compares resource types without case.
  filter = core::startswith(core::lower(attrs.type), "microsoft.securityinsights/settings@")

  # The setting has no value to judge: it is on when the resource exists, so its kind is the answer.
  enforce {
    condition     = core::try(core::lower(attrs.body.kind), "eyeson") != "eyeson"
    error_message = "Leave the EyesOn setting out (eyes_on_enabled = false in the Libre DevOps module), so that Terraform does not give Microsoft engineers access to the workspace's data. Ignore this if your organisation has agreed to that access."
  }
}
