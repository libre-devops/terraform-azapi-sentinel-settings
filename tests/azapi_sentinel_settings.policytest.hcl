policytest {
  targets = ["azapi_sentinel_settings.policy.hcl"]
}

locals {
  setting = "Microsoft.SecurityInsights/settings@2025-10-01-preview"
}

# The module creates no setting until it is asked to. This is the one its minimal example turns on.
resource "azapi_resource" "entity_analytics" {
  attrs = {
    type = local.setting
    body = {
      kind       = "EntityAnalytics"
      properties = { entityProviders = ["AzureActiveDirectory"] }
    }
  }
}

resource "azapi_resource" "ueba" {
  attrs = {
    type = local.setting
    body = {
      kind       = "Ueba"
      properties = { dataSources = ["SigninLogs", "AuditLogs"] }
    }
  }
}

resource "azapi_resource" "anomalies" {
  attrs = {
    type = local.setting
    body = { kind = "Anomalies", properties = {} }
  }
}

resource "azapi_resource" "eyes_on" {
  expect_failure = true
  attrs = {
    type = local.setting
    body = { kind = "EyesOn", properties = {} }
  }
}

# The API asks for a kind, so a body without one is not taken for a safe one.
resource "azapi_resource" "no_kind" {
  expect_failure = true
  attrs = {
    type = local.setting
    body = { properties = {} }
  }
}

resource "azapi_resource" "kind_is_null" {
  expect_failure = true
  attrs = {
    type = local.setting
    body = { kind = null, properties = {} }
  }
}

# Azure takes the type in any case, and so does the policy.
resource "azapi_resource" "type_in_lower_case" {
  expect_failure = true
  attrs = {
    type = "microsoft.securityinsights/settings@2025-10-01-preview"
    body = { kind = "EyesOn", properties = {} }
  }
}

# Other azapi resources are left alone. This one has no kind.
resource "azapi_resource" "something_else" {
  attrs = {
    type = "Microsoft.SecurityInsights/onboardingStates@2025-09-01"
    body = { properties = {} }
  }
}
