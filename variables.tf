variable "anomalies_enabled" {
  description = <<-EOT
    Sentinel's Anomalies setting, which switches anomaly detection for the workspace. true turns it
    on, false turns it off, and null, the default, leaves it as it is. Sentinel turns it on by
    itself when it onboards a workspace.

    Neither terraform destroy nor going back to null changes the setting.
  EOT

  type    = bool
  default = null
}

variable "api_version" {
  description = "API version for Microsoft.SecurityInsights/settings and entityQueries. Only preview versions have them."
  type        = string
  default     = "2025-10-01-preview"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.api_version))
    error_message = "api_version has to look like 2025-10-01-preview."
  }
}

variable "entity_analytics" {
  description = <<-EOT
    Entity analytics: the directories whose users Sentinel syncs to the IdentityInfo table. null, the
    default, leaves the setting alone. Taking it out again later turns it off.

    entity_providers is the whole list, so a directory you leave out is switched off:

    - `AzureActiveDirectory`: Microsoft Entra ID.
    - `ActiveDirectory`: on-premises Active Directory. It needs Microsoft Defender for Identity, with its
      sensor on a domain controller.

    IdentityInfo is billed like any other table. Sentinel syncs the whole directory every 14 days, and
    each changed user in between.
  EOT

  type = object({
    entity_providers = list(string)
  })

  default = null

  validation {
    condition = var.entity_analytics == null || try(alltrue([
      for provider in var.entity_analytics.entity_providers : contains(["ActiveDirectory", "AzureActiveDirectory"], provider)
    ]), false)
    error_message = "entity_analytics.entity_providers can have ActiveDirectory and AzureActiveDirectory."
  }

  validation {
    condition     = var.entity_analytics == null || try(length(var.entity_analytics.entity_providers) > 0, false)
    error_message = "entity_analytics.entity_providers is empty. Name at least one directory, or set entity_analytics = null."
  }

  validation {
    condition     = var.entity_analytics == null || try(length(distinct(var.entity_analytics.entity_providers)) == length(var.entity_analytics.entity_providers), false)
    error_message = "entity_analytics.entity_providers names a directory twice. Name each one once."
  }
}

variable "entity_queries" {
  description = <<-EOT
    Custom activities: queries that add lines to the timeline of an entity page. The map key is a name of
    your choice, and another key makes another activity.

    Once a workspace has one custom activity, its entity pages show only custom activities. To keep one of
    Microsoft's, create it here from its template.

    - `title`: the activity's name.
    - `content`: its line on the timeline. It can use the columns of the result, such as {{IPAddress}}, and
      {{Count}}, which turns rows with the same values into one line.
    - `input_entity_type`: Account, Host or AzureResource, the types Microsoft ships activities for. The API
      accepts more.
    - `query`: KQL that compares with at least one identifier of the entity, written without spaces inside
      the braces. The result needs TimeGenerated and can have up to 10 columns.
    - `required_input_fields_sets`: the identifiers an entity needs for the activity to run. The sets are
      alternatives: [["Account_AadUserId"], ["Account_Name", "Account_UPNSuffix"]] takes an account with
      either. With several sets, join the comparisons in the query with or. Leave it out when the query
      copes with a missing identifier itself.
    - `entities_filter`: only entities that match, such as { Host_OsFamily = ["Windows"] }.
    - `template_name`: the id of the template the activity comes from.
    - `name`: the activity's own name, a GUID. Only to take over one that exists.

    The identifiers of each type:

    - Account: {{Account_AadUserId}}, {{Account_Sid}}, or {{Account_Name}} with {{Account_NTDomain}} or
      {{Account_UPNSuffix}}.
    - Host: {{Host_AzureID}}, {{Host_OMSAgentID}}, or {{Host_HostName}} or {{Host_NetBiosName}} with
      {{Host_NTDomain}} or {{Host_DnsDomain}}.
    - AzureResource: {{AzureResource_ResourceId}}.
  EOT

  type = map(object({
    title             = string
    content           = string
    input_entity_type = string
    query             = string

    description                = optional(string)
    enabled                    = optional(bool, true)
    entities_filter            = optional(map(list(string)), {})
    name                       = optional(string)
    required_input_fields_sets = optional(list(list(string)), [])
    template_name              = optional(string)
  }))

  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for query in var.entity_queries : can(regex("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$", query.name)) if query.name != null])
    error_message = "Every name in entity_queries has to be a GUID. Leave it out to have one made from the map key."
  }

  validation {
    condition = alltrue([
      for query in var.entity_queries : contains([
        "Account", "AzureResource", "CloudApplication", "DNS", "File", "FileHash", "Host",
        "HuntingBookmark", "IP", "IoTDevice", "MailCluster", "MailMessage", "Mailbox", "Malware",
        "Nic", "Process", "RegistryKey", "RegistryValue", "SecurityAlert", "SecurityGroup",
        "SubmissionMail", "URL",
      ], query.input_entity_type)
    ])
    error_message = "Every input_entity_type in entity_queries has to be an entity type of the API, such as Account, Host or AzureResource."
  }

  validation {
    condition = alltrue(flatten([
      for query in var.entity_queries : [for text in [query.title, query.content, query.query] : try(trimspace(text) != "", false)]
    ]))
    error_message = "Every activity in entity_queries needs a title, a content and a query."
  }

  validation {
    condition = alltrue(flatten([
      for query in var.entity_queries : [
        for identifiers in query.required_input_fields_sets : try(length(identifiers) > 0 && length(compact(identifiers)) == length(identifiers), false)
      ]
    ]))
    error_message = "A set in required_input_fields_sets is empty or has an empty identifier. Name the identifiers it asks for, or leave the set out."
  }

  validation {
    condition = length(distinct([for query in var.entity_queries : lower(query.name) if query.name != null])) == length([
      for query in var.entity_queries : query.name if query.name != null
    ])
    error_message = "Two activities in entity_queries have the same name. Give each its own, or leave name out."
  }
}

variable "eyes_on_enabled" {
  description = <<-EOT
    Sentinel's EyesOn setting. true turns it on, false turns it off, and null, the default, leaves it
    as it is. Sentinel turns it on by itself when it onboards a workspace, and deleting the setting,
    which false does, is the only way to turn it off.

    Microsoft does not document what EyesOn permits. It may be the portal's "How do we use your
    data?", which a [third-party page](https://securitydocs.pages.dev/Sentinel/Configuration/settings)
    describes as letting Microsoft's engineers use the workspace's data to tune their models, with a
    way to opt out. That page does not name EyesOn.

    Neither terraform destroy nor going back to null changes the setting.
  EOT

  type    = bool
  default = null
}

variable "resource_timeouts" {
  description = "How long each operation on a setting or an activity may take."

  type = object({
    create = optional(string, "30m")
    read   = optional(string, "5m")
    update = optional(string, "30m")
    delete = optional(string, "30m")
  })

  default  = {}
  nullable = false
}

variable "retry_error_message_regex" {
  description = "Regular expressions for errors to retry until the operation's timeout. Do not match a not-found answer: a setting deleted outside Terraform would then fail every plan."
  type        = list(string)
  default     = []
  nullable    = false
}

variable "schema_validation_enabled" {
  description = "Check the settings and activities against the azapi provider's own schema at plan. Turn it off only for an api_version that the provider does not know yet."
  type        = bool
  default     = true
  nullable    = false
}

variable "sentinel_onboarding_id" {
  description = "Id of the workspace's Sentinel onboarding state, for a run that also onboards the workspace: everything here then waits for the onboarding. The sentinel module has it as onboarding_id, and the log-analytics-workspace module in sentinel_onboarding_ids."
  type        = string
  default     = null
}

variable "ueba" {
  description = <<-EOT
    User and Entity Behaviour Analytics (UEBA). null, the default, leaves the setting alone. Taking it
    out again later turns it off. It works on the users that entity_analytics syncs.

    data_sources is the whole list, so a table you leave out is switched off. The API lists AuditLogs,
    AzureActivity, SecurityEvent (which stands for WindowsEvent as well) and SigninLogs. Microsoft has more,
    such as AWSCloudTrail and Okta_CL, that can only be turned on in the Defender portal, and does not document
    how the API writes them. If you turned some on there, import the setting first and copy their names
    from the plan, or the apply may switch them off.

    UEBA costs nothing extra, but the tables it writes to, such as BehaviorAnalytics, are billed.
  EOT

  type = object({
    data_sources = list(string)
  })

  default = null

  validation {
    condition     = var.ueba == null || try(length(var.ueba.data_sources) > 0, false)
    error_message = "ueba.data_sources is empty. Name at least one table, or set ueba = null."
  }

  validation {
    condition     = var.ueba == null || try(length(distinct(compact(var.ueba.data_sources))) == length(var.ueba.data_sources), false)
    error_message = "ueba.data_sources names a table twice, or has an empty name. Name each table once."
  }
}

variable "workspace_id" {
  description = "Resource id of the Log Analytics workspace that has Sentinel."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("(?i)/providers/Microsoft\\.OperationalInsights/workspaces/[^/]+$", var.workspace_id))
    error_message = "workspace_id has to be the resource id of a Log Analytics workspace, which ends in /workspaces/<name>. The id of an onboarding goes in sentinel_onboarding_id."
  }
}
