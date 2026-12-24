variable "workspace_id" {
  description = "Resource id of the Sentinel-onboarded Log Analytics workspace the settings live under (the azapi parent_id)."
  type        = string

  validation {
    condition     = can(regex("(?i)/providers/Microsoft\\.OperationalInsights/workspaces/[^/]+$", var.workspace_id))
    error_message = "workspace_id must be a Log Analytics workspace resource id."
  }
}

variable "sentinel_onboarding_id" {
  description = "Optional: the id of the workspace's Sentinel onboarding state resource (the sentinel module's onboarding_id, or the log-analytics-workspace module's sentinel_onboarding_ids output). Passing it makes every setting wait for onboarding to complete, closing the race where a freshly onboarded workspace answers 400 not-onboarded to the first call. Omit for a workspace that is already onboarded."
  type        = string
  default     = null
}

variable "api_version" {
  description = <<-EOT
    API version for Microsoft.SecurityInsights/settings and entityQueries.

    Both are PREVIEW ONLY. They are absent from every stable version to date, including 2025-09-01,
    so there is no stable version to pin instead and a preview version is not a shortcut here.
    Variablised so consumers are never pinned to this module's release cadence.
  EOT

  type    = string
  default = "2025-10-01-preview"

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.api_version))
    error_message = "api_version must look like 2025-10-01-preview or 2025-09-01."
  }
}

# -------------------------------------------------------------------------------------------------
# The four settings kinds. Each is a workspace singleton whose resource name IS its kind, so none of
# them takes a name.
#
# Presence is the toggle. A PUT enables the setting and a DELETE disables it, which has a
# consequence worth stating plainly: setting one of the booleans below to false does not turn a
# setting off unless this module turned it on. Terraform only deletes what it created, so a setting
# enabled by hand in the portal stays enabled and unmanaged. To take it over, enable it here once so
# the module owns it, then set it to false.
# -------------------------------------------------------------------------------------------------

variable "ueba" {
  description = <<-EOT
    User and Entity Behaviour Analytics, or null to leave it unmanaged.

    data_sources are the tables UEBA enriches. Each one has to actually be flowing into the
    workspace: naming a table with no connector behind it is accepted by the API and simply
    produces no behavioural data, which looks identical to UEBA not working.

    UEBA itself costs nothing extra, but it writes to tables of its own, such as BehaviorAnalytics
    and IdentityInfo, which are billed like any other. The sign-in logs it reads need Entra ID P1 or
    P2 before they can be sent to the workspace.
  EOT

  type = object({
    data_sources = list(string)
  })

  default = null

  validation {
    condition = var.ueba == null ? true : alltrue([
      for data_source in var.ueba.data_sources :
      contains(["AuditLogs", "AzureActivity", "SecurityEvent", "SigninLogs"], data_source)
    ])
    error_message = "ueba data_sources must be drawn from AuditLogs, AzureActivity, SecurityEvent, SigninLogs."
  }

  validation {
    condition     = var.ueba == null ? true : length(var.ueba.data_sources) > 0
    error_message = "ueba needs at least one data source. Set ueba = null to leave the setting unmanaged instead."
  }

  validation {
    condition     = var.ueba == null ? true : length(var.ueba.data_sources) == length(distinct(var.ueba.data_sources))
    error_message = "ueba data_sources contains duplicates."
  }
}

variable "entity_analytics" {
  description = <<-EOT
    Entity analytics, or null to leave it unmanaged. entity_providers are the identity directories
    synced into the IdentityInfo table, which is what gives an entity page its context.

    AzureActiveDirectory syncs Entra ID. ActiveDirectory syncs on-premises AD, and needs Defender
    for Identity connected; naming it without that connection yields an empty sync rather than an
    error.

    This is the setting UEBA depends on for identity enrichment, so enabling ueba without it is
    usually a half-configuration.
  EOT

  type = object({
    entity_providers = list(string)
  })

  default = null

  validation {
    condition = var.entity_analytics == null ? true : alltrue([
      for provider in var.entity_analytics.entity_providers :
      contains(["ActiveDirectory", "AzureActiveDirectory"], provider)
    ])
    error_message = "entity_analytics entity_providers must be drawn from ActiveDirectory, AzureActiveDirectory."
  }

  validation {
    condition     = var.entity_analytics == null ? true : length(var.entity_analytics.entity_providers) > 0
    error_message = "entity_analytics needs at least one entity provider. Set entity_analytics = null to leave the setting unmanaged instead."
  }

  validation {
    condition     = var.entity_analytics == null ? true : length(var.entity_analytics.entity_providers) == length(distinct(var.entity_analytics.entity_providers))
    error_message = "entity_analytics entity_providers contains duplicates."
  }
}

variable "anomalies_enabled" {
  description = <<-EOT
    Whether the Anomalies setting is enabled. This is the workspace level switch for Sentinel's
    built-in anomaly detection; the individual anomaly rules and their observation tuning belong to
    the sentinel-alert-rule module, not here.

    The setting carries no writable properties: it exists or it does not. See the note above about
    false not disabling something this module never enabled.
  EOT

  type    = bool
  default = false
}

variable "eyes_on_enabled" {
  description = <<-EOT
    Whether the EyesOn setting is enabled. EyesOn permits Microsoft engineers to access workspace
    data when investigating a support case or improving detections.

    This is a data governance decision rather than a detection one, so it is off by default and
    should be a deliberate, recorded choice in any regulated estate.
  EOT

  type    = bool
  default = false
}

# -------------------------------------------------------------------------------------------------
# Entity queries.
# -------------------------------------------------------------------------------------------------

variable "entity_queries" {
  description = <<-EOT
    Custom activities, keyed by a handle of your choice. Each is a query that adds rows to the
    timeline of a user's or host's entity page, which is where an analyst decides what an alert
    means, and is otherwise set up by hand in every workspace.

    Only the Activity kind can be created. Expansion and Insight queries are Microsoft's own
    templates and are read only.

    input_entity_type is Account or Host. The API lists more types, but Microsoft documents custom
    activities for users and hosts only.

    query names the entity by its identifiers, and Sentinel needs at least one:
      Account  {{Account_Sid}}, {{Account_AadUserId}}, or {{Account_Name}} together with
               {{Account_NTDomain}} or {{Account_UPNSuffix}}
      Host     {{Host_AzureID}}, {{Host_OMSAgentID}}, or {{Host_HostName}} or {{Host_NetBiosName}}
               together with {{Host_NTDomain}} or {{Host_DnsDomain}}
    The result needs TimeGenerated, which places a row on the timeline, and can have up to 10
    columns.

    required_input_fields_sets says which identifiers an entity needs for the activity to run. The
    sets are alternatives: [["Account_Name", "Account_UPNSuffix"], ["Account_AadUserId"]] is met by
    an account with either. Put every identifier the query uses in one of them. With more than one
    set, join the comparisons in the query with or, because an entity that meets one set may lack
    what the others ask for. Check blocks warn about a query without an identifier and about an
    identifier that no set asks for.

    content is the line on the timeline. It can name the columns of the result, such as
    {{IPAddress}}, and {{Count}}, which turns rows with the same values into one line.

    name overrides the generated resource name, which is otherwise derived deterministically from
    the map key. Set it only when adopting an activity that already exists.
  EOT

  type = map(object({
    title             = string
    content           = string
    query             = string
    input_entity_type = string

    required_input_fields_sets = list(list(string))

    description     = optional(string)
    entities_filter = optional(map(list(string)))
    enabled         = optional(bool, true)
    name            = optional(string)
  }))

  default = {}

  validation {
    condition = alltrue([
      for query in var.entity_queries : contains([
        "Account", "AzureResource", "CloudApplication", "DNS", "File", "FileHash", "Host",
        "HuntingBookmark", "IP", "IoTDevice", "MailCluster", "MailMessage", "Mailbox", "Malware",
        "Nic", "Process", "RegistryKey", "RegistryValue", "SecurityAlert", "SecurityGroup",
        "SubmissionMail", "URL",
      ], query.input_entity_type)
    ])
    error_message = "entity_queries input_entity_type must be a supported Sentinel entity type: Account, AzureResource, CloudApplication, DNS, File, FileHash, Host, HuntingBookmark, IP, IoTDevice, MailCluster, MailMessage, Mailbox, Malware, Nic, Process, RegistryKey, RegistryValue, SecurityAlert, SecurityGroup, SubmissionMail, URL."
  }

  validation {
    condition     = alltrue([for query in var.entity_queries : length(query.required_input_fields_sets) > 0])
    error_message = "Each entity query needs at least one required input field set. An empty list means the activity can never match an entity, so it would never appear."
  }

  validation {
    condition = alltrue([
      for query in var.entity_queries :
      alltrue([for field_set in query.required_input_fields_sets : length(field_set) > 0])
    ])
    error_message = "An entity query has an empty required input field set. Remove the empty set rather than shipping one that matches nothing."
  }

  validation {
    condition     = alltrue([for query in var.entity_queries : trimspace(query.query) != ""])
    error_message = "Each entity query needs a non-empty query."
  }
}

# -------------------------------------------------------------------------------------------------
# azapi behaviour.
# -------------------------------------------------------------------------------------------------

variable "schema_validation_enabled" {
  description = "azapi's embedded schema validation. Left on, plans catch typos early; the embedded schema can lag a brand-new api_version, so turn it off if a plan rejects a property the live API accepts."
  type        = bool
  default     = true
}

variable "retry_error_message_regex" {
  description = "Optional azapi retry: a list of regexes matched against error messages that should be retried (Sentinel occasionally answers a transient conflict while workspace onboarding settles)."
  type        = list(string)
  default     = null
}

variable "resource_timeouts" {
  description = "Per-operation timeouts applied to every resource this module creates."

  type = object({
    create = optional(string, "30m")
    read   = optional(string, "5m")
    update = optional(string, "30m")
    delete = optional(string, "30m")
  })

  default = {}
}
