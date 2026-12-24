data "cloudflare_account" "this" {
  count = var.account_id == null ? 1 : 0

  filter = {
    name = var.account_name
  }
}

locals {
  account_id = var.account_id != null ? var.account_id : data.cloudflare_account.this[0].id
}

# ---------------------------------------------------------------------------------------------------------------------
# CUSTOM LISTS
# ---------------------------------------------------------------------------------------------------------------------

resource "cloudflare_list" "this" {
  for_each = var.lists

  account_id  = local.account_id
  name        = each.key
  kind        = each.value.kind
  description = each.value.description
  items       = [for i in each.value.items : { ip = i.ip, asn = i.asn, comment = i.comment }]
}

# ---------------------------------------------------------------------------------------------------------------------
# NOTIFICATION POLICIES
# ---------------------------------------------------------------------------------------------------------------------

resource "cloudflare_notification_policy" "this" {
  for_each = var.notification_policies

  account_id     = local.account_id
  name           = each.value.name
  alert_type     = each.value.alert_type
  description    = each.value.description
  enabled        = each.value.enabled
  alert_interval = each.value.alert_interval

  # Only the destination kinds in use are sent; an empty kind reads back as absent.
  mechanisms = {
    for kind, ids in { email = each.value.emails, webhooks = each.value.webhooks, pagerduty = each.value.pagerduty } :
    kind => [for id in ids : { id = id }] if length(ids) > 0
  }

  # The JSON round trip turns the map into an object holding just the filters given, which is the shape the
  # provider's filters attribute takes.
  filters = length(each.value.filters) > 0 ? jsondecode(jsonencode(each.value.filters)) : null
}
