# ---------------------------------------------------------------------------------------------------------------------
# ADOPT EXISTING OBJECTS
# With adopt_existing = true every list and policy that already exists in the account gets an import block whose ID
# is looked up live (lists by name, policies by alert type and name), so the first plan reads "N to import". An
# object that is in the inputs but not in the account gets no import block and is planned as a create.
# Import blocks only work when this module is the root module, which is always the case under Terragrunt.
# ---------------------------------------------------------------------------------------------------------------------

variable "adopt_existing" {
  description = "Import the account's existing lists and notification policies into state instead of creating them."
  type        = bool
  default     = false
}

data "cloudflare_lists" "adopt" {
  count      = var.adopt_existing && length(var.lists) > 0 ? 1 : 0
  account_id = local.account_id
}

data "cloudflare_notification_policies" "adopt" {
  count      = var.adopt_existing && length(var.notification_policies) > 0 ? 1 : 0
  account_id = local.account_id
}

locals {
  adopt_list_lookup = length(data.cloudflare_lists.adopt) > 0 ? {
    for name in keys(var.lists) : name => one([for l in data.cloudflare_lists.adopt[0].result : l.id if l.name == name])
  } : {}

  adopt_notification_policy_lookup = length(data.cloudflare_notification_policies.adopt) > 0 ? {
    for k, v in var.notification_policies : k => one([
      for p in data.cloudflare_notification_policies.adopt[0].result : p.id
      if p.name == v.name && p.alert_type == v.alert_type
    ])
  } : {}

  adopt_list_ids                = { for k, id in local.adopt_list_lookup : k => id if id != null }
  adopt_notification_policy_ids = { for k, id in local.adopt_notification_policy_lookup : k => id if id != null }
}

import {
  for_each = local.adopt_list_ids
  to       = cloudflare_list.this[each.key]
  id       = "${local.account_id}/${each.value}"
}

import {
  for_each = local.adopt_notification_policy_ids
  to       = cloudflare_notification_policy.this[each.key]
  id       = "${local.account_id}/${each.value}"
}
