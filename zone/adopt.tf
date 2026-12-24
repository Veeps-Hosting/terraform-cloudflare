# ---------------------------------------------------------------------------------------------------------------------
# ADOPT AN EXISTING ZONE
# With adopt_existing = true every enabled resource gets an import block whose ID is looked up live, so the first
# plan on an existing zone reads "N to import" instead of "N to add". Once imported the blocks are no-ops; leave the
# flag on or turn it off, either way is safe. An object that is in the inputs but not on the zone gets no import
# block and is planned as a create, so new records, routes and rules can be added while the flag is on.
# Import blocks only work when this module is the root module, which is always the case under Terragrunt.
# ---------------------------------------------------------------------------------------------------------------------

variable "adopt_existing" {
  description = "Import the zone's existing Cloudflare objects into state instead of creating them."
  type        = bool
  default     = false
}

data "cloudflare_rulesets" "adopt" {
  count   = var.adopt_existing ? 1 : 0
  zone_id = local.zone_id
}

data "cloudflare_dns_records" "adopt" {
  count   = var.adopt_existing && var.manage_dns_records && length(var.dns_records) > 0 ? 1 : 0
  zone_id = local.zone_id
}

data "cloudflare_healthchecks" "adopt" {
  count   = var.adopt_existing && length(var.healthchecks) > 0 ? 1 : 0
  zone_id = local.zone_id
}

data "cloudflare_certificate_packs" "adopt" {
  count   = var.adopt_existing && length(var.advanced_certificates) > 0 ? 1 : 0
  zone_id = local.zone_id
}

data "cloudflare_zone_lockdowns" "adopt" {
  count   = var.adopt_existing && length(var.zone_lockdowns) > 0 ? 1 : 0
  zone_id = local.zone_id
}

data "cloudflare_access_rules" "adopt" {
  count   = var.adopt_existing && length(var.ip_access_rules) > 0 ? 1 : 0
  zone_id = local.zone_id
}

data "cloudflare_workers_routes" "adopt" {
  count   = var.adopt_existing && length(var.workers_routes) > 0 ? 1 : 0
  zone_id = local.zone_id
}

locals {
  adopt_ruleset_ids = var.adopt_existing ? {
    for r in data.cloudflare_rulesets.adopt[0].rulesets : r.phase => r.id if r.kind == "zone"
  } : {}

  # Each lookup maps an input key to the live object's ID, or to null when the zone has no such object yet. The
  # nulls are dropped below so that only objects that exist get an import block.
  adopt_dns_lookup = length(data.cloudflare_dns_records.adopt) > 0 ? {
    for k, v in var.dns_records : k => one([
      for r in data.cloudflare_dns_records.adopt[0].result : r.id if r.name == v.name && r.type == v.type
    ])
  } : {}

  adopt_healthcheck_lookup = length(data.cloudflare_healthchecks.adopt) > 0 ? {
    for k, v in var.healthchecks : k => one([for h in data.cloudflare_healthchecks.adopt[0].result : h.id if h.name == k])
  } : {}

  adopt_certificate_lookup = length(data.cloudflare_certificate_packs.adopt) > 0 ? {
    for k, v in var.advanced_certificates : k => one([
      for c in data.cloudflare_certificate_packs.adopt[0].result : c.id
      if c.type == "advanced" && toset(c.hosts) == toset(v.hosts)
    ])
  } : {}

  # A lockdown rule has no name, so its description identifies it.
  adopt_lockdown_lookup = length(data.cloudflare_zone_lockdowns.adopt) > 0 ? {
    for k, v in var.zone_lockdowns : k => one([
      for l in data.cloudflare_zone_lockdowns.adopt[0].result : l.id if l.description == v.description
    ])
  } : {}

  # The zone's list also returns rules owned by a user or the account; only zone-scoped ones can be imported here.
  adopt_access_rule_lookup = length(data.cloudflare_access_rules.adopt) > 0 ? {
    for k, v in var.ip_access_rules : k => one([
      for r in data.cloudflare_access_rules.adopt[0].result : r.id
      if r.scope.type == "zone" && r.configuration.target == v.target && r.configuration.value == v.value
    ])
  } : {}

  adopt_workers_route_lookup = length(data.cloudflare_workers_routes.adopt) > 0 ? {
    for k, v in var.workers_routes : k => one([
      for r in data.cloudflare_workers_routes.adopt[0].result : r.id if r.pattern == v.pattern
    ])
  } : {}

  adopt_dns_ids           = { for k, id in local.adopt_dns_lookup : k => id if id != null }
  adopt_healthcheck_ids   = { for k, id in local.adopt_healthcheck_lookup : k => id if id != null }
  adopt_certificate_ids   = { for k, id in local.adopt_certificate_lookup : k => id if id != null }
  adopt_lockdown_ids      = { for k, id in local.adopt_lockdown_lookup : k => id if id != null }
  adopt_access_rule_ids   = { for k, id in local.adopt_access_rule_lookup : k => id if id != null }
  adopt_workers_route_ids = { for k, id in local.adopt_workers_route_lookup : k => id if id != null }

  adopt_phase_ruleset_ids = {
    for phase in keys(var.phase_rulesets) : phase => local.adopt_ruleset_ids[phase]
    if contains(keys(local.adopt_ruleset_ids), phase)
  }

  adopt_singletons = var.adopt_existing ? toset(compact([
    var.manage_bot_management ? "bot_management" : "",
    var.manage_managed_transforms ? "managed_transforms" : "",
    var.manage_tiered_caching ? "tiered_caching" : "",
    local.manage_cache_reserve ? "cache_reserve" : "",
    var.manage_url_normalization ? "url_normalization" : "",
    local.manage_universal_ssl ? "universal_ssl" : "",
    local.manage_total_tls ? "total_tls" : "",
    var.manage_leaked_credential_check ? "leaked_credential_check" : "",
    var.manage_authenticated_origin_pulls ? "authenticated_origin_pulls" : "",
  ])) : toset([])
}

import {
  for_each = { for k, v in local.zone_settings : k => v if var.adopt_existing && var.manage_zone_settings }
  to       = cloudflare_zone_setting.this[each.key]
  id       = "${local.zone_id}/${each.key}"
}

import {
  for_each = local.adopt_dns_ids
  to       = cloudflare_dns_record.this[each.key]
  id       = "${local.zone_id}/${each.value}"
}

import {
  for_each = local.adopt_healthcheck_ids
  to       = cloudflare_healthcheck.this[each.key]
  id       = "${local.zone_id}/${each.value}"
}

import {
  for_each = local.adopt_certificate_ids
  to       = cloudflare_certificate_pack.this[each.key]
  id       = "${local.zone_id}/${each.value}"
}

import {
  for_each = var.manage_custom_firewall_rules && length(local.custom_firewall_rules) > 0 && contains(keys(local.adopt_ruleset_ids), "http_request_firewall_custom") ? toset(["this"]) : toset([])
  to       = cloudflare_ruleset.custom_firewall[0]
  id       = "zones/${local.zone_id}/${local.adopt_ruleset_ids["http_request_firewall_custom"]}"
}

import {
  for_each = var.manage_managed_waf && length(local.managed_waf_rules) > 0 && contains(keys(local.adopt_ruleset_ids), "http_request_firewall_managed") ? toset(["this"]) : toset([])
  to       = cloudflare_ruleset.managed_waf[0]
  id       = "zones/${local.zone_id}/${local.adopt_ruleset_ids["http_request_firewall_managed"]}"
}

import {
  for_each = var.manage_cache_rules && length(local.cache_rules) > 0 && contains(keys(local.adopt_ruleset_ids), "http_request_cache_settings") ? toset(["this"]) : toset([])
  to       = cloudflare_ruleset.cache[0]
  id       = "zones/${local.zone_id}/${local.adopt_ruleset_ids["http_request_cache_settings"]}"
}

import {
  for_each = length(local.rate_limit_rules) > 0 && contains(keys(local.adopt_ruleset_ids), "http_ratelimit") ? toset(["this"]) : toset([])
  to       = cloudflare_ruleset.rate_limit[0]
  id       = "zones/${local.zone_id}/${local.adopt_ruleset_ids["http_ratelimit"]}"
}

import {
  for_each = length(var.origin_secret_hosts) > 0 && contains(keys(local.adopt_ruleset_ids), "http_request_late_transform") ? toset(["this"]) : toset([])
  to       = cloudflare_ruleset.origin_secret[0]
  id       = "zones/${local.zone_id}/${local.adopt_ruleset_ids["http_request_late_transform"]}"
}

import {
  for_each = local.adopt_phase_ruleset_ids
  to       = cloudflare_ruleset.phase[each.key]
  id       = "zones/${local.zone_id}/${each.value}"
}

import {
  for_each = local.adopt_lockdown_ids
  to       = cloudflare_zone_lockdown.this[each.key]
  id       = "${local.zone_id}/${each.value}"
}

import {
  for_each = local.adopt_access_rule_ids
  to       = cloudflare_access_rule.this[each.key]
  id       = "zones/${local.zone_id}/${each.value}"
}

import {
  for_each = local.adopt_workers_route_ids
  to       = cloudflare_workers_route.this[each.key]
  id       = "${local.zone_id}/${each.value}"
}

import {
  for_each = contains(local.adopt_singletons, "bot_management") ? toset(["this"]) : toset([])
  to       = cloudflare_bot_management.this[0]
  id       = local.zone_id
}

import {
  for_each = contains(local.adopt_singletons, "managed_transforms") ? toset(["this"]) : toset([])
  to       = cloudflare_managed_transforms.this[0]
  id       = local.zone_id
}

import {
  for_each = contains(local.adopt_singletons, "tiered_caching") ? toset(["this"]) : toset([])
  to       = cloudflare_argo_tiered_caching.this[0]
  id       = local.zone_id
}

import {
  for_each = contains(local.adopt_singletons, "tiered_caching") ? toset(["this"]) : toset([])
  to       = cloudflare_tiered_cache.this[0]
  id       = local.zone_id
}

import {
  for_each = contains(local.adopt_singletons, "cache_reserve") ? toset(["this"]) : toset([])
  to       = cloudflare_zone_cache_reserve.this[0]
  id       = local.zone_id
}

import {
  for_each = contains(local.adopt_singletons, "url_normalization") ? toset(["this"]) : toset([])
  to       = cloudflare_url_normalization_settings.this[0]
  id       = local.zone_id
}

import {
  for_each = contains(local.adopt_singletons, "universal_ssl") ? toset(["this"]) : toset([])
  to       = cloudflare_universal_ssl_setting.this[0]
  id       = local.zone_id
}

import {
  for_each = contains(local.adopt_singletons, "total_tls") ? toset(["this"]) : toset([])
  to       = cloudflare_total_tls.this[0]
  id       = local.zone_id
}

import {
  for_each = contains(local.adopt_singletons, "leaked_credential_check") ? toset(["this"]) : toset([])
  to       = cloudflare_leaked_credential_check.this[0]
  id       = local.zone_id
}

import {
  for_each = contains(local.adopt_singletons, "authenticated_origin_pulls") ? toset(["this"]) : toset([])
  to       = cloudflare_authenticated_origin_pulls_settings.this[0]
  id       = local.zone_id
}
