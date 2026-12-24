# ---------------------------------------------------------------------------------------------------------------------
# ZONE
# ---------------------------------------------------------------------------------------------------------------------

variable "zone_name" {
  description = "Zone apex, e.g. judo.bank. The zone must already exist; this module looks it up, it never creates or deletes it."
  type        = string
}

# ---------------------------------------------------------------------------------------------------------------------
# FEATURE SWITCHES
# Each switch adds or removes a whole resource family. Turning one off on an adopted zone DESTROYS the resources in
# state (which, for most singletons, resets that setting to the Cloudflare default). Use `terragrunt state rm` first
# if you want Terraform to let go without touching the zone.
# ---------------------------------------------------------------------------------------------------------------------

variable "manage_zone_settings" {
  description = "Manage zone settings (SSL/TLS, caching level, security level, HTTP versions, ...)."
  type        = bool
  default     = true
}

variable "manage_dns_records" {
  description = "Manage the DNS records in var.dns_records."
  type        = bool
  default     = true
}

variable "manage_custom_firewall_rules" {
  description = "Manage the zone's custom WAF rules (http_request_firewall_custom phase)."
  type        = bool
  default     = true
}

variable "manage_managed_waf" {
  description = "Manage deployment of the Cloudflare Managed and OWASP rulesets (http_request_firewall_managed phase)."
  type        = bool
  default     = true
}

variable "manage_cache_rules" {
  description = "Manage cache rules (http_request_cache_settings phase)."
  type        = bool
  default     = true
}

variable "manage_bot_management" {
  description = "Manage Super Bot Fight Mode / AI bot settings."
  type        = bool
  default     = true
}

variable "manage_managed_transforms" {
  description = "Manage Cloudflare managed request/response header transforms."
  type        = bool
  default     = true
}

variable "manage_tiered_caching" {
  description = "Manage Argo tiered caching, smart tiered cache topology and (unless manage_cache_reserve says otherwise) cache reserve."
  type        = bool
  default     = true
}

variable "manage_cache_reserve" {
  description = "Manage Cache Reserve. null follows manage_tiered_caching. Set false on zones without the Cache Reserve subscription: the API answers 1135 there, so the resource can be neither imported nor written."
  type        = bool
  default     = null
}

variable "manage_url_normalization" {
  description = "Manage URL normalization settings."
  type        = bool
  default     = true
}

variable "manage_ssl" {
  description = "Manage Universal SSL and Total TLS enablement. manage_universal_ssl and manage_total_tls override it for one of the two."
  type        = bool
  default     = true
}

variable "manage_universal_ssl" {
  description = "Manage the Universal SSL toggle. null follows manage_ssl."
  type        = bool
  default     = null
}

variable "manage_total_tls" {
  description = "Manage the Total TLS toggle. null follows manage_ssl. Set false on partial (CNAME setup) zones: the API reads the setting there but refuses writes with 1468."
  type        = bool
  default     = null
}

variable "manage_leaked_credential_check" {
  description = "Manage the leaked credential check toggle."
  type        = bool
  default     = true
}

variable "manage_content_scanning" {
  description = "Manage the content (upload) scanning toggle. Off by default: provider 5.26 can't import it, so adopting a zone would re-create it."
  type        = bool
  default     = false
}

variable "manage_authenticated_origin_pulls" {
  description = "Manage the zone-level Authenticated Origin Pulls toggle."
  type        = bool
  default     = true
}

# ---------------------------------------------------------------------------------------------------------------------
# ZONE SETTINGS
# The shared baseline lives in locals.tf. These inputs cover settings where the adopted zones diverge; defaults are
# Cloudflare's own defaults.
# ---------------------------------------------------------------------------------------------------------------------

variable "websockets" {
  description = "Allow WebSocket connections through the proxy."
  type        = bool
  default     = true
}

variable "opportunistic_onion" {
  description = "Advertise an onion service to Tor clients."
  type        = bool
  default     = true
}

variable "pseudo_ipv4" {
  description = "Pseudo IPv4 for IPv6 visitors: off, add_header or overwrite_header."
  type        = string
  default     = "off"

  validation {
    condition     = contains(["off", "add_header", "overwrite_header"], var.pseudo_ipv4)
    error_message = "pseudo_ipv4 must be off, add_header or overwrite_header."
  }
}

variable "max_upload" {
  description = "Maximum request body size in MB (Business plan allows up to 200)."
  type        = number
  default     = 100
}

variable "challenge_ttl" {
  description = "Seconds a visitor who passes a challenge stays trusted."
  type        = number
  default     = 1800
}

variable "ciphers" {
  description = "Allowed edge TLS cipher suites. Empty list means Cloudflare's default set."
  type        = list(string)
  default     = []
}

variable "zone_settings_overrides" {
  description = "Escape hatch: map of setting_id => value merged over the baseline and the inputs above. A setting_id that is not in the baseline is added to the managed set."
  type        = any
  default     = {}
}

variable "zone_settings_exclude" {
  description = "Setting IDs to leave unmanaged, for a zone whose plan or type rejects a baseline setting. Excluding a setting that is already in state plans a destroy of that resource: `state rm` it first."
  type        = list(string)
  default     = []
}

# ---------------------------------------------------------------------------------------------------------------------
# DNS
# Partial (CNAME) zones only hold the proxied records; authoritative DNS lives elsewhere.
# ---------------------------------------------------------------------------------------------------------------------

variable "dns_records" {
  description = "Records keyed by a stable label. Use the full FQDN for name."
  type = map(object({
    name    = string
    type    = string
    content = string
    proxied = optional(bool, true)
    ttl     = optional(number, 1)
    comment = optional(string)
  }))
  default = {}
}

# ---------------------------------------------------------------------------------------------------------------------
# CUSTOM FIREWALL RULES
# Rule order: firewall_rules_head, Icinga allowlist, ip_allowlists, Block XML-RPC, AI bot block, firewall_rules_tail.
# Head/tail take raw cloudflare_ruleset rule objects (action, expression, description, action_parameters, logging,
# ref ...) for anything client-specific.
# ---------------------------------------------------------------------------------------------------------------------

variable "firewall_rules_head" {
  description = "Raw custom rules evaluated before the generated allowlists."
  type        = any
  default     = []
}

variable "firewall_rules_tail" {
  description = "Raw custom rules evaluated after every generated rule."
  type        = any
  default     = []
}

# ---------------------------------------------------------------------------------------------------------------------
# RATE LIMITING RULES
# The http_ratelimit entrypoint holds rate_limit_rules (raw rule objects: action, expression, description, ratelimit
# ...) followed by one generated rule per path_rate_limits entry. Both empty (the default) creates no ruleset.
# Plan limits apply: Business allows 5 rules, counting by IP or by IP with NAT support, periods up to 600 s and
# mitigation timeouts up to 86400 s.
# ---------------------------------------------------------------------------------------------------------------------

variable "rate_limit_rules" {
  description = "Raw rate limiting rules (http_ratelimit entrypoint), evaluated before the path_rate_limits rules."
  type        = any
  default     = []
}

variable "path_rate_limits" {
  description = <<-EOT
    Per-path rate limits: one rule each, in the order given, after rate_limit_rules. A request counts towards a limit
    when it meets every condition set: one of hosts, one of methods, one of paths (compared with path_operator) and
    none of exclude_path_contains. Paths are compared with the lower-cased request path, so the module lower-cases
    the values given here.

      name                   label; the default description and ref are built from it
      hosts, methods         empty means any
      paths                  at least one path value
      path_operator          starts_with (default), ends_with, contains, eq or matches (a regular expression,
                             used as written: write it in lower case)
      exclude_path_contains  substrings that take a request out of the limit
      url_decode             percent-decode the path (recursively) before comparing
      requests, period       requests allowed per period (seconds), per counter
      per                    what one counter is: ip (default) or visitor (IP with NAT support)
      characteristics        raw counting characteristics; replaces per
      mitigation_timeout     seconds the action lasts once the limit is passed. Default: the period, or 0 for the
                             challenge actions, which is the only value Cloudflare takes for them below Enterprise
      action                 block (default), managed_challenge, js_challenge, challenge or log
      counting_expression    count only the requests that match this expression instead of the rule's own
  EOT
  type = list(object({
    name                  = string
    description           = optional(string)
    ref                   = optional(string)
    enabled               = optional(bool, true)
    hosts                 = optional(list(string), [])
    methods               = optional(list(string), [])
    paths                 = list(string)
    path_operator         = optional(string, "starts_with")
    exclude_path_contains = optional(list(string), [])
    url_decode            = optional(bool, false)
    requests              = number
    period                = number
    per                   = optional(string, "ip")
    characteristics       = optional(list(string))
    mitigation_timeout    = optional(number)
    action                = optional(string, "block")
    counting_expression   = optional(string)
  }))
  default = []

  validation {
    condition     = length(distinct([for l in var.path_rate_limits : l.name])) == length(var.path_rate_limits)
    error_message = "path_rate_limits: each name must be unique."
  }

  validation {
    condition     = alltrue([for l in var.path_rate_limits : length(l.paths) > 0 && alltrue([for p in l.paths : p != ""])])
    error_message = "path_rate_limits: each limit needs at least one non-empty path."
  }

  validation {
    condition     = alltrue([for l in var.path_rate_limits : contains(["starts_with", "ends_with", "contains", "eq", "matches"], l.path_operator)])
    error_message = "path_rate_limits: path_operator must be starts_with, ends_with, contains, eq or matches."
  }

  validation {
    condition     = alltrue([for l in var.path_rate_limits : contains(["ip", "visitor"], l.per)])
    error_message = "path_rate_limits: per must be ip or visitor."
  }

  validation {
    condition     = alltrue([for l in var.path_rate_limits : contains(["block", "managed_challenge", "js_challenge", "challenge", "log"], l.action)])
    error_message = "path_rate_limits: action must be block, managed_challenge, js_challenge, challenge or log."
  }

  validation {
    # The periods Cloudflare lists as supported; the longest one a zone may use depends on its plan.
    condition = alltrue([for l in var.path_rate_limits : contains(
      [10, 15, 20, 30, 40, 45, 60, 90, 120, 180, 240, 300, 480, 600, 900, 1200, 1800, 2400, 3600, 65535, 86400], l.period
    )])
    error_message = "path_rate_limits: period must be one of 10, 15, 20, 30, 40, 45, 60, 90, 120, 180, 240, 300, 480, 600, 900, 1200, 1800, 2400, 3600, 65535 or 86400 seconds."
  }

  validation {
    condition     = alltrue([for l in var.path_rate_limits : l.requests >= 1 && floor(l.requests) == l.requests])
    error_message = "path_rate_limits: requests must be a whole number of 1 or more."
  }

  validation {
    condition     = alltrue([for l in var.path_rate_limits : l.mitigation_timeout == null ? true : l.mitigation_timeout >= 0])
    error_message = "path_rate_limits: mitigation_timeout can't be negative."
  }
}

variable "icinga_allowlist" {
  description = "Let the Veeps Icinga monitoring hosts skip WAF, rate limiting and bot fight mode."
  type        = bool
  default     = true
}

variable "icinga_allowlist_ips" {
  description = "Icinga monitoring source addresses (bare IPs or CIDRs)."
  type        = list(string)
  default     = ["45.63.24.180", "2001:19f0:5801:11db:5400:5ff:fe4a:2c13"]
}

variable "icinga_allowlist_extra_ips" {
  description = "Addresses appended to icinga_allowlist_ips for this zone."
  type        = list(string)
  default     = []
}

variable "ip_allowlists" {
  description = "Further skip-everything allowlists, evaluated in order after the Icinga allowlist."
  type = list(object({
    description = string
    ips         = list(string)
    ref         = optional(string)
  }))
  default = []
}

variable "block_xmlrpc" {
  description = "Block /xmlrpc.php."
  type        = bool
  default     = true
}

variable "block_ai_bots_by_user_agent" {
  description = "Return 402 to AI crawlers matched by user agent (the rule Cloudflare's AI Crawl Control writes)."
  type        = bool
  default     = true
}

variable "ai_bot_user_agents" {
  description = "User agent substrings blocked by the AI bot rule."
  type        = list(string)
  default = [
    "archive.org_bot", "ChatGPT-User", "DuckAssistBot", "meta-externalfetcher", "MistralAI-User",
    "OAI-SearchBot", "Perplexity-User", "PerplexityBot", "ProRataInc",
  ]
}

variable "rule_refs" {
  description = <<-EOT
    Override the ref of a generated rule, keyed by: icinga_allowlist, block_xmlrpc, block_ai_bots,
    waf_cloudflare_managed, waf_owasp, cache_bypass_health_check, cache_bypass_admin, cache_everything, cache_bypass_hosts.
    Adopted zones set these to the refs Cloudflare assigned, so import doesn't rewrite the rules.
  EOT
  type        = map(string)
  default     = {}
}

# ---------------------------------------------------------------------------------------------------------------------
# MANAGED WAF
# Rule order (http_request_firewall_managed): managed_waf_rules_head, Cloudflare Managed Ruleset,
# managed_waf_rules_before_owasp, OWASP Core Ruleset, managed_waf_rules_tail.
#
# The three raw lists take cloudflare_ruleset rule objects: skip rules (WAF exceptions) and execute rules for other
# managed rulesets. A skip rule only affects the execute rules after it, so an exception for the Cloudflare Managed
# Ruleset belongs in head, and one for OWASP alone can sit in before_owasp.
#
# Cloudflare lets a zone deploy each managed ruleset once, so the OWASP paranoia level, threshold and action hold for
# the whole zone. To treat one path differently, add a skip rule for it.
# ---------------------------------------------------------------------------------------------------------------------

variable "managed_waf_rules_head" {
  description = "Raw rules placed before the Cloudflare Managed Ruleset: exceptions that apply to every managed ruleset below."
  type        = any
  default     = []
}

variable "managed_waf_rules_before_owasp" {
  description = "Raw rules placed between the Cloudflare Managed Ruleset and the OWASP Core Ruleset."
  type        = any
  default     = []
}

variable "managed_waf_rules_tail" {
  description = "Raw rules placed after the OWASP Core Ruleset."
  type        = any
  default     = []
}

variable "waf_cloudflare_managed" {
  description = "Deploy the Cloudflare Managed Ruleset."
  type        = bool
  default     = true
}

variable "waf_cloudflare_managed_overrides" {
  description = "overrides block for the Cloudflare Managed Ruleset execute rule (action, enabled, rules, categories). null = none."
  type        = any
  default     = null
}

variable "waf_owasp" {
  description = "Deploy the Cloudflare OWASP Core Ruleset."
  type        = bool
  default     = true
}

variable "waf_owasp_overrides" {
  description = "Configure the OWASP ruleset with the paranoia level, threshold and action below. false deploys it with no overrides at all, which is how some older zones run it: every paranoia level stays on, with Cloudflare's default threshold and action."
  type        = bool
  default     = true
}

variable "waf_owasp_paranoia_level" {
  description = "OWASP paranoia level, 1 to 4. Level N runs the rules of levels 1 to N; each step up catches more attacks and more legitimate requests. Ignored when waf_owasp_disabled_categories is set."
  type        = number
  default     = 1

  validation {
    condition     = contains([1, 2, 3, 4], var.waf_owasp_paranoia_level)
    error_message = "waf_owasp_paranoia_level must be 1, 2, 3 or 4."
  }
}

variable "waf_owasp_disabled_categories" {
  description = "OWASP categories switched off, as an explicit list. null (the default) derives the list from waf_owasp_paranoia_level."
  type        = list(string)
  default     = null
}

variable "waf_owasp_score_threshold" {
  description = "OWASP anomaly score threshold: 60 low, 40 medium, 25 high sensitivity. A lower number blocks more."
  type        = number
  default     = 40
}

variable "waf_owasp_action" {
  description = "Action when the OWASP anomaly score is exceeded. null keeps the ruleset default (block)."
  type        = string
  default     = null
}

# ---------------------------------------------------------------------------------------------------------------------
# CACHE RULES
# Rule order (http_request_cache_settings): cache_rules_head, Cache Everything, health check bypass, admin bypass,
# host bypass, cache_rules_tail. Every matching rule applies and a later rule overrides an earlier one.
# ---------------------------------------------------------------------------------------------------------------------

variable "cache_rules_head" {
  description = "Raw cache rules placed before the generated ones (which override them where both match)."
  type        = any
  default     = []
}

variable "cache_rules_tail" {
  description = "Raw cache rules placed after the generated ones (and overriding them where both match)."
  type        = any
  default     = []
}

variable "cache_bypass_health_check" {
  description = "Never cache the origin health check endpoint."
  type        = bool
  default     = true
}

variable "health_check_path" {
  description = "Origin health check path."
  type        = string
  default     = "/health_check.php"
}

variable "health_check_path_operator" {
  description = "How the health check cache bypass matches the path: eq or contains."
  type        = string
  default     = "eq"

  validation {
    condition     = contains(["eq", "contains"], var.health_check_path_operator)
    error_message = "health_check_path_operator must be eq or contains."
  }
}

variable "cache_bypass_admin_paths" {
  description = "Path substrings that bypass cache (CMS admin and login). Empty list drops the rule."
  type        = list(string)
  default     = ["/wp-admin", "/wp-login"]
}

variable "cache_bypass_admin_description" {
  description = "Name of the admin cache-bypass rule. The default keeps the existing WordPress name so adopted zones see no change."
  type        = string
  default     = "Wordpress Admin Cache-Bypass"
}

variable "cache_everything" {
  description = "Cache every response, HTML included. Emitted first; the bypass rules follow it and win."
  type        = bool
  default     = false
}

variable "cache_bypass_hosts" {
  description = "Hostnames whose responses always bypass Cloudflare cache (set_cache_settings cache=false). Scopes a cache bypass to specific hostnames in a shared zone. Empty list drops the rule."
  type        = list(string)
  default     = []
}

# ---------------------------------------------------------------------------------------------------------------------
# OTHER RULESET PHASES
# Entrypoint rulesets for phases this module has no dedicated inputs for: redirects, header and URL transforms,
# origin rules, configuration rules, compression, custom errors.
# ---------------------------------------------------------------------------------------------------------------------

variable "phase_rulesets" {
  description = <<-EOT
    Raw rules per phase: a map of phase name => list of cloudflare_ruleset rule objects, e.g.
    http_request_dynamic_redirect, http_request_transform, http_response_headers_transform, http_request_origin,
    http_config_settings. Each entry makes this module authoritative for that phase. Phases with dedicated inputs
    (custom firewall, managed WAF, rate limiting, cache settings, URL normalization) are refused here.
  EOT
  type        = any
  default     = {}

  validation {
    condition = alltrue([for phase in keys(var.phase_rulesets) : !contains([
      "http_request_firewall_custom", "http_request_firewall_managed", "http_ratelimit", "http_request_cache_settings",
      "http_request_sanitize",
    ], phase)])
    error_message = "phase_rulesets: use the dedicated inputs for http_request_firewall_custom, http_request_firewall_managed, http_ratelimit, http_request_cache_settings and http_request_sanitize."
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# ZONE LOCKDOWN, IP ACCESS RULES, WORKERS ROUTES
# Each map is keyed by a stable label of your choosing; the key is the resource address, so renaming a key replaces
# the object.
# ---------------------------------------------------------------------------------------------------------------------

variable "zone_lockdowns" {
  description = <<-EOT
    Zone Lockdown rules: only the listed addresses may reach the listed URLs. ips takes bare addresses and CIDR
    ranges, kept in the order given. Adoption finds the live rule by its description, so adopted rules need unique
    descriptions. Leave priority unset on an adopted rule: the provider can't read a rule's priority back, so
    setting one plans a delete and re-create of the rule.
  EOT
  type = map(object({
    description = optional(string)
    urls        = list(string)
    ips         = list(string)
    paused      = optional(bool, false)
    priority    = optional(number)
  }))
  default = {}

  validation {
    condition     = alltrue([for l in values(var.zone_lockdowns) : length(l.urls) > 0 && length(l.ips) > 0])
    error_message = "zone_lockdowns: each rule needs at least one URL and one address."
  }
}

variable "ip_access_rules" {
  description = <<-EOT
    Zone-scoped IP Access rules. target is ip, ip6, ip_range, asn or country; mode is block, challenge,
    js_challenge, managed_challenge or whitelist. A whitelist entry skips custom rules, rate limiting and the managed
    WAF for that source, so keep those rare. Rules owned by a user or by the account don't belong here: they show up
    in the zone's list but this module can't manage them.
  EOT
  type = map(object({
    mode   = string
    target = optional(string, "ip")
    value  = string
    notes  = optional(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for r in values(var.ip_access_rules) : contains(["block", "challenge", "js_challenge", "managed_challenge", "whitelist"], r.mode)])
    error_message = "ip_access_rules: mode must be block, challenge, js_challenge, managed_challenge or whitelist."
  }

  validation {
    condition     = alltrue([for r in values(var.ip_access_rules) : contains(["ip", "ip6", "ip_range", "asn", "country"], r.target)])
    error_message = "ip_access_rules: target must be ip, ip6, ip_range, asn or country."
  }
}

variable "workers_routes" {
  description = <<-EOT
    Workers routes. script names the Worker that runs on the pattern; leave it out to keep the route with no Worker,
    which also switches Workers off for that pattern when a broader route would otherwise match. The Worker itself is
    not managed here.
  EOT
  type = map(object({
    pattern = string
    script  = optional(string)
  }))
  default = {}
}

# ---------------------------------------------------------------------------------------------------------------------
# BOT MANAGEMENT
# ---------------------------------------------------------------------------------------------------------------------

variable "bot_preference_sync_enabled" {
  description = "Sync AI bot preferences with Cloudflare's recommended list. null leaves it unmanaged (import can't read it)."
  type        = bool
  default     = null
}

variable "is_robots_txt_managed" {
  description = "Let Cloudflare prepend AI crawler directives to robots.txt."
  type        = bool
  default     = false
}

variable "bot_management_overrides" {
  description = "Override any other bot management attribute in the baseline (see locals.tf)."
  type        = any
  default     = {}
}

# ---------------------------------------------------------------------------------------------------------------------
# MANAGED TRANSFORMS
# ---------------------------------------------------------------------------------------------------------------------

variable "managed_request_headers_enabled" {
  description = "Managed request header transforms to switch on, e.g. add_visitor_location_headers, remove_visitor_ip_headers."
  type        = list(string)
  default     = []
}

variable "managed_response_headers_enabled" {
  description = "Managed response header transforms to switch on, e.g. add_security_headers, remove_x-powered-by_header."
  type        = list(string)
  default     = []
}

# ---------------------------------------------------------------------------------------------------------------------
# CACHING / URL NORMALIZATION / SSL / MISC TOGGLES
# ---------------------------------------------------------------------------------------------------------------------

variable "tiered_caching" {
  description = "Argo tiered caching."
  type        = bool
  default     = true
}

variable "smart_tiered_cache" {
  description = "Smart tiered cache topology."
  type        = bool
  default     = true
}

variable "cache_reserve" {
  description = "Cache Reserve (R2-backed persistent cache; billed on usage)."
  type        = bool
  default     = true
}

variable "url_normalization_type" {
  description = "URL normalization type: cloudflare or rfc3986."
  type        = string
  default     = "cloudflare"
}

variable "url_normalization_scope" {
  description = "URL normalization scope: incoming, both or none."
  type        = string
  default     = "incoming"
}

variable "universal_ssl" {
  description = "Universal SSL certificates for the zone."
  type        = bool
  default     = true
}

variable "total_tls" {
  description = "Total TLS (issue certificates for every proxied hostname)."
  type        = bool
  default     = false
}

variable "advanced_certificates" {
  description = <<-EOT
    Advanced certificate packs keyed by a stable label. Every attribute forces replacement, so adopted packs must
    match the live pack exactly. prevent_destroy guards against a plan that would delete a live certificate.
  EOT
  type = map(object({
    hosts                 = list(string)
    certificate_authority = optional(string, "google")
    validation_method     = optional(string, "http")
    validity_days         = optional(number, 90)
  }))
  default = {}
}

variable "leaked_credential_check" {
  description = "Leaked credential detection."
  type        = bool
  default     = true
}

variable "content_scanning" {
  description = "Malicious upload content scanning."
  type        = bool
  default     = false
}

variable "authenticated_origin_pulls" {
  description = "Zone-level Authenticated Origin Pulls (Cloudflare presents a client cert to the origin)."
  type        = bool
  default     = false
}

# ---------------------------------------------------------------------------------------------------------------------
# HEALTH CHECKS
# ---------------------------------------------------------------------------------------------------------------------

variable "healthchecks" {
  description = "Standalone health checks keyed by name."
  type = map(object({
    address               = string
    description           = optional(string)
    type                  = optional(string, "HTTPS")
    interval              = optional(number, 60)
    retries               = optional(number, 2)
    timeout               = optional(number, 5)
    suspended             = optional(bool, false)
    check_regions         = optional(list(string), ["OC"])
    consecutive_fails     = optional(number, 1)
    consecutive_successes = optional(number, 1)
    method                = optional(string, "GET")
    path                  = optional(string, "/health_check.php")
    port                  = optional(number, 443)
    expected_codes        = optional(list(string), ["200"])
    expected_body         = optional(string, "")
    follow_redirects      = optional(bool, false)
    allow_insecure        = optional(bool, false)
    header                = optional(map(list(string)))
  }))
  default = {}
}

# ---------------------------------------------------------------------------------------------------------------------
# ORIGIN SECRET
# One request header rule (http_request_late_transform) that sets a shared secret on origin requests for the listed
# hosts. The origin refuses requests without it (e.g. openvox profile::nginx_waf_lucee require_edge_secret). The "set"
# operation replaces any value a client sends.
# ---------------------------------------------------------------------------------------------------------------------

variable "origin_secret_hosts" {
  description = "Hostnames whose origin requests carry the origin secret header. Empty creates no ruleset."
  type        = list(string)
  default     = []
}

variable "origin_secret_header" {
  description = "Header name. Must match the origin's edge_secret_header."
  type        = string
  default     = "X-Origin-Secret"
}

variable "origin_secret_value" {
  description = "Header value, 64 lowercase hex characters. Pass it from the environment; never commit it."
  type        = string
  default     = null
  sensitive   = true

  validation {
    condition     = var.origin_secret_value == null ? true : can(regex("^[0-9a-f]{64}$", var.origin_secret_value))
    error_message = "origin_secret_value must be 64 lowercase hex characters."
  }
}
