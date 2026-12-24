# Zone entrypoint rulesets. Each one is authoritative for its phase: rules added in the dashboard get removed on the
# next apply, so put them in the leaf instead.
#
# rules go through jsondecode(jsonencode()) because generated and raw rules have different object shapes (e.g.
# overrides with and without action); the round trip turns the list into a tuple the provider converts per element.

locals {
  ip_expression = { for ip in distinct(concat(var.icinga_allowlist_ips, var.icinga_allowlist_extra_ips, flatten(var.ip_allowlists[*].ips))) :
    ip => strcontains(ip, "/") ? "(ip.src in {${ip}})" : "(ip.src eq ${ip})"
  }

  icinga_rule = var.icinga_allowlist ? [{
    description       = "Icinga External URL Whitelist"
    action            = "skip"
    action_parameters = local.skip_all_parameters
    expression        = join(" or ", [for ip in concat(var.icinga_allowlist_ips, var.icinga_allowlist_extra_ips) : local.ip_expression[ip]])
    logging           = { enabled = true }
    ref               = local.refs.icinga_allowlist
  }] : []

  allowlist_rules = [for a in var.ip_allowlists : {
    description       = a.description
    action            = "skip"
    action_parameters = local.skip_all_parameters
    expression        = join(" or ", [for ip in a.ips : local.ip_expression[ip]])
    logging           = { enabled = true }
    ref               = coalesce(a.ref, replace(lower(a.description), "/[^a-z0-9]+/", "_"))
  }]

  xmlrpc_rule = var.block_xmlrpc ? [{
    description = "Block XML-RPC"
    action      = "block"
    expression  = "(http.request.uri.path contains \"/xmlrpc.php\")"
    ref         = local.refs.block_xmlrpc
  }] : []

  ai_bots_rule = var.block_ai_bots_by_user_agent ? [{
    description = "AI Crawl Control - Block AI bots by User Agent"
    action      = "block"
    action_parameters = {
      response = {
        content      = jsonencode({ message = "Please contact the site owner for access." })
        content_type = "application/json"
        status_code  = 402
      }
    }
    expression = "(http.request.uri.path ne \"/robots.txt\") and (${join(" or ", [for ua in var.ai_bot_user_agents : "(http.user_agent contains \"${ua}\")"])})"
    ref        = local.refs.block_ai_bots
  }] : []

  custom_firewall_rules = concat(
    var.firewall_rules_head,
    local.icinga_rule,
    local.allowlist_rules,
    local.xmlrpc_rule,
    local.ai_bots_rule,
    var.firewall_rules_tail,
  )

  # A key that has nothing to say is left out rather than set to null: a null of unknown type inside these tuples
  # crashes concat(), which is why leaves used to pass an overrides object even when they wanted none. The for
  # expressions are how a key is made optional; a conditional can't return objects of two different shapes.
  waf_cloudflare_managed_rule = var.waf_cloudflare_managed ? [{
    action = "execute"
    action_parameters = merge(
      { id = local.cloudflare_managed_ruleset_id, version = "latest" },
      { for k, v in { overrides = var.waf_cloudflare_managed_overrides } : k => v if v != null },
    )
    expression = "true"
    ref        = local.refs.waf_cloudflare_managed
  }] : []

  # An explicit category list is passed on as given, empty included, so zones adopted with one see no change. A list
  # derived from the paranoia level is left out when empty (level 4 switches nothing off).
  waf_owasp_overrides = merge(
    {
      for k, v in { categories = [for c in local.owasp_disabled_categories : { category = c, enabled = false }] } :
      k => v if var.waf_owasp_disabled_categories != null || length(local.owasp_disabled_categories) > 0
    },
    {
      rules = [{
        id              = local.owasp_anomaly_score_rule_id
        score_threshold = var.waf_owasp_score_threshold
        action          = var.waf_owasp_action
      }]
    },
  )

  waf_owasp_rule = var.waf_owasp ? [{
    action = "execute"
    action_parameters = merge(
      { id = local.owasp_ruleset_id, version = "latest" },
      { for k, v in { overrides = local.waf_owasp_overrides } : k => v if var.waf_owasp_overrides },
    )
    expression = "true"
    ref        = local.refs.waf_owasp
  }] : []

  managed_waf_rules = concat(
    var.managed_waf_rules_head,
    local.waf_cloudflare_managed_rule,
    var.managed_waf_rules_before_owasp,
    local.waf_owasp_rule,
    var.managed_waf_rules_tail,
  )

  # ---------------------------------------------------------------------------------------------------------------
  # Per-path rate limits.
  # Paths are compared with the lower-cased request path, so the values are lower-cased here too: a limit written
  # with a capital letter would otherwise never match. A regular expression (matches) is passed through as written,
  # because lower-casing one changes its meaning (\D is not \d). Backslashes and double quotes are escaped for the
  # rules language.
  # ---------------------------------------------------------------------------------------------------------------
  rate_limit_counter = { ip = "ip.src", visitor = "cf.unique_visitor_id" }

  path_rate_limit_terms = [for l in var.path_rate_limits : {
    field = l.url_decode ? "lower(url_decode(http.request.uri.path, \"r\"))" : "lower(http.request.uri.path)"
    paths = [
      for p in l.paths : replace(replace(l.path_operator == "matches" ? p : lower(p), "\\", "\\\\"), "\"", "\\\"")
    ]
    excludes = [for x in l.exclude_path_contains : replace(replace(lower(x), "\\", "\\\\"), "\"", "\\\"")]
  }]

  path_rate_limit_rules = [for i, l in var.path_rate_limits : {
    description = coalesce(l.description, "Rate limit ${l.name}")
    action      = l.action
    enabled     = l.enabled
    expression = format("(%s)", join(" and ", concat(
      length(l.hosts) == 0 ? [] : [
        length(l.hosts) == 1
        ? "http.host eq \"${l.hosts[0]}\""
        : "http.host in {${join(" ", [for h in l.hosts : "\"${h}\""])}}"
      ],
      length(l.methods) == 0 ? [] : [
        "http.request.method in {${join(" ", [for m in l.methods : "\"${upper(m)}\""])}}"
      ],
      [format(length(l.paths) == 1 ? "%s" : "(%s)", join(" or ", [
        for p in local.path_rate_limit_terms[i].paths : (
          contains(["starts_with", "ends_with"], l.path_operator)
          ? "${l.path_operator}(${local.path_rate_limit_terms[i].field}, \"${p}\")"
          : "${local.path_rate_limit_terms[i].field} ${l.path_operator} \"${p}\""
        )
      ]))],
      [for x in local.path_rate_limit_terms[i].excludes : "not ${local.path_rate_limit_terms[i].field} contains \"${x}\""],
    )))
    ratelimit = merge(
      {
        characteristics     = l.characteristics != null ? l.characteristics : [local.rate_limit_counter[l.per], "cf.colo.id"]
        period              = l.period
        requests_per_period = l.requests
        mitigation_timeout = (
          l.mitigation_timeout != null ? l.mitigation_timeout :
          contains(["managed_challenge", "js_challenge", "challenge"], l.action) ? 0 : l.period
        )
      },
      { for k, v in { counting_expression = l.counting_expression } : k => v if v != null },
    )
    ref = coalesce(l.ref, "path_rate_limit_${replace(lower(l.name), "/[^a-z0-9]+/", "_")}")
  }]

  rate_limit_rules = concat(var.rate_limit_rules, local.path_rate_limit_rules)

  # Order matters. In the cache settings phase every matching rule applies and a later rule overrides an earlier
  # one. Cache Everything matches every request, so it goes first and the bypass rules follow it. Until 1.5 it sat
  # after the health check and admin bypasses and silently cancelled both.
  cache_rules = concat(
    var.cache_rules_head,
    var.cache_everything ? [{
      description       = "Cache Everything"
      action            = "set_cache_settings"
      action_parameters = { cache = true }
      expression        = "true"
      ref               = local.refs.cache_everything
    }] : [],
    var.cache_bypass_health_check ? [{
      description       = "Wordpress Health Check Cache Bypass"
      action            = "set_cache_settings"
      action_parameters = { cache = false }
      expression        = "(http.request.uri.path ${var.health_check_path_operator} \"${var.health_check_path}\")"
      ref               = local.refs.cache_bypass_health_check
    }] : [],
    length(var.cache_bypass_admin_paths) > 0 ? [{
      description       = var.cache_bypass_admin_description
      action            = "set_cache_settings"
      action_parameters = { cache = false }
      expression        = join(" or ", [for p in var.cache_bypass_admin_paths : "(http.request.uri.path contains \"${p}\")"])
      ref               = local.refs.cache_bypass_admin
    }] : [],
    length(var.cache_bypass_hosts) > 0 ? [{
      description       = "Cache Bypass Hosts"
      action            = "set_cache_settings"
      action_parameters = { cache = false }
      expression        = join(" or ", [for h in var.cache_bypass_hosts : "(http.host eq \"${h}\")"])
      ref               = local.refs.cache_bypass_hosts
    }] : [],
    var.cache_rules_tail,
  )
}

resource "cloudflare_ruleset" "custom_firewall" {
  count = var.manage_custom_firewall_rules && length(local.custom_firewall_rules) > 0 ? 1 : 0

  zone_id = local.zone_id
  name    = "default"
  kind    = "zone"
  phase   = "http_request_firewall_custom"
  rules   = jsondecode(jsonencode(local.custom_firewall_rules))
}

resource "cloudflare_ruleset" "managed_waf" {
  count = var.manage_managed_waf && length(local.managed_waf_rules) > 0 ? 1 : 0

  zone_id = local.zone_id
  name    = "default"
  kind    = "zone"
  phase   = "http_request_firewall_managed"
  rules   = jsondecode(jsonencode(local.managed_waf_rules))
}

resource "cloudflare_ruleset" "cache" {
  count = var.manage_cache_rules && length(local.cache_rules) > 0 ? 1 : 0

  zone_id = local.zone_id
  name    = "default"
  kind    = "zone"
  phase   = "http_request_cache_settings"
  rules   = jsondecode(jsonencode(local.cache_rules))
}

resource "cloudflare_ruleset" "rate_limit" {
  count = length(local.rate_limit_rules) > 0 ? 1 : 0

  zone_id = local.zone_id
  name    = "default"
  kind    = "zone"
  phase   = "http_ratelimit"
  rules   = jsondecode(jsonencode(local.rate_limit_rules))
}

# Origin secret header. Built directly rather than through jsondecode(jsonencode()) so only the header value is marked
# sensitive in a plan. Both guards matter: without a value the plan fails, instead of sending an empty header (or no
# rule at all), either of which 403s every request at an origin that requires the header.
resource "cloudflare_ruleset" "origin_secret" {
  count = length(var.origin_secret_hosts) > 0 ? 1 : 0

  zone_id = local.zone_id
  name    = "default"
  kind    = "zone"
  phase   = "http_request_late_transform"
  rules = [{
    description = "Origin secret header"
    action      = "rewrite"
    action_parameters = {
      headers = {
        (var.origin_secret_header) = {
          operation = "set"
          value     = var.origin_secret_value
        }
      }
    }
    expression = "(http.host in {${join(" ", [for h in var.origin_secret_hosts : "\"${h}\""])}})"
    ref        = "origin_secret"
  }]

  lifecycle {
    precondition {
      condition     = var.origin_secret_value != null && var.origin_secret_value != ""
      error_message = "origin_secret_hosts is set, so origin_secret_value is required."
    }
  }
}

# Entrypoint rulesets for the phases without dedicated inputs (redirects, transforms, origin and configuration
# rules ...). The late transform phase belongs to the origin secret when that is in use.
resource "cloudflare_ruleset" "phase" {
  for_each = var.phase_rulesets

  zone_id = local.zone_id
  name    = "default"
  kind    = "zone"
  phase   = each.key
  rules   = jsondecode(jsonencode(each.value))

  lifecycle {
    precondition {
      condition     = !(each.key == "http_request_late_transform" && length(var.origin_secret_hosts) > 0)
      error_message = "phase_rulesets can't hold http_request_late_transform while origin_secret_hosts is set: the origin secret rule owns that phase."
    }
  }
}
