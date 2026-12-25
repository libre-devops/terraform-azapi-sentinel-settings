terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    # 2.12.0 is the first version that knows the default api_version, and older ones refuse it.
    azapi = {
      source  = "Azure/azapi"
      version = ">= 2.12.0, < 3.0.0"
    }
  }
}
