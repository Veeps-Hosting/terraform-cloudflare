# ---------------------------------------------------------------------------------------------------------------------
# ACCOUNT
# ---------------------------------------------------------------------------------------------------------------------

variable "account_name" {
  description = "Account name, used to look the account up. The token needs Account Settings read for that; where it has none, set account_id instead."
  type        = string
  default     = null
}

variable "account_id" {
  description = "Account ID. Set it to skip the lookup by account_name."
  type        = string
  default     = null
}

# ---------------------------------------------------------------------------------------------------------------------
# CUSTOM LISTS
# Zone rules refer to a list by name ($name), so a rule can change who it applies to without the rule changing.
# The module is authoritative for each list it manages: an entry added in the dashboard is removed on the next apply.
# A list can't be deleted while a rule still refers to it.
# ---------------------------------------------------------------------------------------------------------------------

variable "lists" {
  description = <<-EOT
    Custom lists keyed by list name. kind is ip (addresses and CIDR ranges, the default) or asn. Each item is one
    address or AS number with an optional comment saying whose it is.
  EOT
  type = map(object({
    kind        = optional(string, "ip")
    description = optional(string)
    items = optional(list(object({
      ip      = optional(string)
      asn     = optional(number)
      comment = optional(string)
    })), [])
  }))
  default = {}

  validation {
    condition     = alltrue([for name in keys(var.lists) : can(regex("^[a-z0-9_]{1,50}$", name))])
    error_message = "lists: a list name holds lower-case letters, digits and underscores only, 50 characters at most."
  }

  validation {
    condition     = alltrue([for l in values(var.lists) : contains(["ip", "asn"], l.kind)])
    error_message = "lists: kind must be ip or asn. Hostname and redirect lists are not handled by this module."
  }

  validation {
    condition = alltrue(flatten([for l in values(var.lists) : [
      for i in l.items : l.kind == "ip" ? i.ip != null && i.asn == null : i.asn != null && i.ip == null
    ]]))
    error_message = "lists: every item of an ip list needs ip (and no asn); every item of an asn list needs asn (and no ip)."
  }

  validation {
    condition = alltrue([for l in values(var.lists) :
      length(distinct([for i in l.items : l.kind == "ip" ? i.ip : tostring(i.asn)])) == length(l.items)
    ])
    error_message = "lists: an address or AS number appears twice in one list."
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# NOTIFICATION POLICIES
# ---------------------------------------------------------------------------------------------------------------------

variable "notification_policies" {
  description = <<-EOT
    Notification (alerting) policies keyed by a stable label.

      name            policy name as shown in the dashboard
      alert_type      Cloudflare alert type, e.g. dos_attack_l7, clickhouse_alert_fw_anomaly, universal_ssl_event_type
      emails          addresses to notify
      webhooks, pagerduty   destination IDs (the destinations themselves are not managed here)
      filters         alert-type specific filters, each a list of strings, e.g. { zones = ["<zone id>"] }
  EOT
  type = map(object({
    name           = string
    alert_type     = string
    description    = optional(string)
    enabled        = optional(bool, true)
    emails         = optional(list(string), [])
    webhooks       = optional(list(string), [])
    pagerduty      = optional(list(string), [])
    filters        = optional(map(list(string)), {})
    alert_interval = optional(string)
  }))
  default = {}

  validation {
    condition = alltrue([for p in values(var.notification_policies) :
      length(p.emails) + length(p.webhooks) + length(p.pagerduty) > 0
    ])
    error_message = "notification_policies: each policy needs at least one email, webhook or PagerDuty destination."
  }

  validation {
    condition     = length(distinct([for p in values(var.notification_policies) : "${p.alert_type}/${p.name}"])) == length(var.notification_policies)
    error_message = "notification_policies: two policies share the same alert_type and name."
  }
}
