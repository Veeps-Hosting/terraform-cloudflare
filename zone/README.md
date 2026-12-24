# zone

Manages one Cloudflare zone's configuration: zone settings, proxied DNS records, custom WAF rules, rate limits,
managed WAF deployment, cache rules, bot management, managed transforms, tiered caching, SSL toggles, advanced
certificates, health checks, Zone Lockdown, IP Access rules and Workers routes. Every resource family has a
`manage_*` switch or an empty default; the zone itself is looked up, never created or deleted.

Built from the Allan Gray (allangray.com.au) and Judo Bank (judo.bank) zones in September 2026. Where the two agreed,
the value became a module default; where they differed, it became an input. Release 1.7 added what a zone with a
large hand-built rule set needs: raw rule slots in every phase, an OWASP paranoia level, rate limits by path, and
the older security features (Zone Lockdown, IP Access rules) that such zones still carry. Every 1.7 input defaults
to the 1.6 behaviour, so an existing leaf plans the same on both.

Account-level objects (custom lists, notification policies) are in the [`account`](../account/) module.

## Usage (Terragrunt)

```hcl
terraform {
  source = "github.com/Veeps-Hosting/terraform-cloudflare//zone?ref=1.7"

  extra_arguments "cloudflare_token" {
    commands = concat(get_terraform_commands_that_need_vars(), ["state", "show"])
    env_vars = { CLOUDFLARE_API_TOKEN = get_env("CLOUDFLARE_API_TOKEN_<CLIENT>") }
  }
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

inputs = {
  zone_name      = "example.com"
  adopt_existing = true # first run on a zone that already exists
  dns_records = {
    www = { name = "www.example.com", type = "CNAME", content = "origin.example.net" }
  }
}
```

Live examples: tf-infra-live `main/datacentre-syd3/allan-gray/cloudflare_waf` and judocapital
`judo-website-cloudflare/main/judo.bank`.

The module declares `backend "s3" {}` and no provider block. The provider reads `CLOUDFLARE_API_TOKEN`, which the
leaf sets through `extra_arguments`, so the token never lands on disk.

## Adopting an existing zone

Set `adopt_existing = true`. The module then adds an import block for every enabled resource and looks up each
object's ID live. The first plan should read `N to import, 0 to add, 0 to change, 0 to destroy`. Anything else means
an input doesn't match the live zone: fix the input, don't apply. Once imported, the blocks do nothing.

Rulesets are authoritative for their phase. To keep an import from rewriting rules, pass the refs Cloudflare
assigned (`rule_refs`, and `ref` on raw rules). Pull them from `GET /zones/<id>/rulesets/<ruleset_id>`.

An object that is in the inputs but not on the zone gets no import block and is planned as a create, so `N to add`
on a first plan names the inputs that matched nothing. DNS records are matched by name and type, Zone Lockdown rules
by description, IP Access rules by target and value, Workers routes by pattern.

Three things the provider can't express, each of which shows as a change on a first plan:

- A WAF exception that names a managed ruleset with an empty list of rules to skip. The entry skips nothing; leave
  it out of the input and the first apply removes it.
- The priority of a Zone Lockdown rule: it isn't read back, so setting it replaces the rule. Leave it unset.
- `bot_preference_sync_enabled` and `cf_robots_variant`: not read on import. Set them after the import.

## Rule order

A raw rule is a `cloudflare_ruleset` rule object, passed as is. Generated rules come from the switches and lists
named below.

Custom WAF (`http_request_firewall_custom`):

1. `firewall_rules_head` (raw rules, client-specific)
2. Icinga allowlist (`icinga_allowlist`, `icinga_allowlist_ips` + `icinga_allowlist_extra_ips`)
3. `ip_allowlists`, in order
4. Block `/xmlrpc.php` (`block_xmlrpc`)
5. AI crawler block by user agent (`block_ai_bots_by_user_agent`)
6. `firewall_rules_tail`

Rate limiting (`http_ratelimit`): `rate_limit_rules` (raw), then one rule per entry of `path_rate_limits`.

Managed WAF (`http_request_firewall_managed`):

1. `managed_waf_rules_head` (raw: exceptions for everything below)
2. Cloudflare Managed Ruleset (`waf_cloudflare_managed`, `waf_cloudflare_managed_overrides`)
3. `managed_waf_rules_before_owasp` (raw: other managed rulesets, exceptions for OWASP alone)
4. OWASP Core Ruleset (`waf_owasp`, see below)
5. `managed_waf_rules_tail` (raw)

A skip rule only affects the execute rules after it, which is why there are three slots.

Cache (`http_request_cache_settings`): `cache_rules_head` (raw), Cache Everything, health check bypass, admin
bypass, host bypass, `cache_rules_tail` (raw). Every matching rule applies and a later one overrides an earlier one.

Any other phase (`http_request_dynamic_redirect`, `http_request_transform`, `http_response_headers_transform`,
`http_request_origin`, `http_config_settings`, ...): `phase_rulesets = { <phase> = [raw rules] }`.

## OWASP paranoia level and threshold

```hcl
waf_owasp_paranoia_level  = 2       # 1 (default) to 4: level N runs the rules of levels 1 to N
waf_owasp_score_threshold = 25      # 60 low, 40 medium (default), 25 high sensitivity
waf_owasp_action          = "block" # or managed_challenge, log; null keeps the ruleset default
```

A higher level and a lower threshold both catch more attacks and more legitimate requests, so raise one at a time
and watch Security Events before the next step. `waf_owasp_disabled_categories` still takes an explicit category
list and wins over the level. `waf_owasp_overrides = false` deploys the ruleset with no overrides at all, which is
how some older zones run it.

Cloudflare lets a zone deploy each managed ruleset once, so the level, threshold and action hold for the whole
zone. To treat one path differently, put a skip rule in `managed_waf_rules_before_owasp`:

```hcl
managed_waf_rules_before_owasp = [{
  description       = "No OWASP scoring on the upload endpoint"
  action            = "skip"
  action_parameters = { rulesets = ["4814384a9e5d4991b9815dcfc25d2f1f"] } # Cloudflare OWASP Core Ruleset
  expression        = "(http.request.uri.path eq \"/api/upload\")"
  logging           = { enabled = true }
}]
```

## Rate limits by path

```hcl
path_rate_limits = [
  {
    name                  = "search"
    hosts                 = ["www.example.com"]
    paths                 = ["/search/"]  # starts_with by default
    exclude_path_contains = ["/suggest"]  # fetched on every keystroke, so not counted
    requests              = 60
    period                = 600           # seconds
    mitigation_timeout    = 3600          # block for an hour
    per                   = "visitor"     # ip (default) or visitor (IP with NAT support)
  },
  {
    name          = "login"
    methods       = ["POST"]
    paths         = ["/login"]
    path_operator = "contains"
    url_decode    = true                  # match percent-encoded spellings too
    requests      = 10
    period        = 60
    action        = "managed_challenge"
  },
]
```

Each entry becomes one rule after `rate_limit_rules`, in the order given. Paths are compared with the lower-cased
request path. The mitigation timeout defaults to the period, or to 0 for the challenge actions, the only value
Cloudflare takes for them below Enterprise. How many rules a zone may have, the longest period and the counters on
offer depend on its plan. `rate_limit_rules` still takes raw rules for anything this shape doesn't cover.

## Zone Lockdown, IP Access rules, Workers routes

```hcl
zone_lockdowns = {
  admin = { description = "Admin: office and VPN only", urls = ["www.example.com/admin*"], ips = ["192.0.2.10", "198.51.100.0/24"] }
}
ip_access_rules = {
  scanner = { mode = "block", value = "203.0.113.7", notes = "Scanner seen in origin logs" }
}
workers_routes = {
  www        = { pattern = "www.example.com/*", script = "maintenance-page" }
  www_static = { pattern = "www.example.com/static/*" } # no script: Workers stay off for this pattern
}
```

A Workers route with no `script` keeps Workers off its pattern, so a maintenance or queue Worker goes on and comes
off by changing one value. The Worker's code is deployed outside this module.

## Shared vs configurable

| Area | Shared default | Configurable per zone |
|---|---|---|
| Zone settings | 42 settings in `locals.tf` (SSL full, min TLS 1.2, TLS 1.3 zrt, cache level aggressive, security level medium, HSTS off, ...) | `websockets`, `opportunistic_onion`, `pseudo_ipv4`, `max_upload`, `challenge_ttl`, `ciphers`; `zone_settings_overrides` (also adds settings the baseline doesn't cover); `zone_settings_exclude` for settings a zone rejects |
| Custom WAF | Icinga allowlist, XML-RPC block, AI crawler block | head/tail rules, extra allowlists, extra Icinga IPs |
| Rate limiting | none | `path_rate_limits`, `rate_limit_rules` (raw) |
| Origin secret | none | `origin_secret_hosts`, `origin_secret_header`, `origin_secret_value` (sensitive; http_request_late_transform phase) |
| Managed WAF | Cloudflare Managed + OWASP (paranoia level 1, threshold 40) | `waf_cloudflare_managed_overrides`, `waf_owasp_paranoia_level`, `waf_owasp_score_threshold`, `waf_owasp_action`, `waf_owasp_overrides`, three raw rule slots |
| Cache rules | Cache Everything (if enabled) first, then health check bypass, admin bypass, host bypass; a later rule wins | `health_check_path(_operator)`, `cache_bypass_admin_paths`, `cache_bypass_admin_description`, `cache_everything`, `cache_rules_head`, `cache_rules_tail` |
| Other phases | none | `phase_rulesets` (raw rules per phase) |
| Bot management | SBFM managed_challenge, static resources exempt, AI bots blocked, optimize WordPress | `is_robots_txt_managed`, `bot_preference_sync_enabled`, `bot_management_overrides` |
| Transforms | none | `managed_request_headers_enabled`, `managed_response_headers_enabled` |
| Caching / SSL | Tiered cache, smart topology, cache reserve on; Universal SSL on; Total TLS off | one bool each; `manage_cache_reserve`, `manage_universal_ssl`, `manage_total_tls` to leave one unmanaged |
| Certificates / health checks | none | `advanced_certificates`, `healthchecks` |
| Zone Lockdown, IP Access rules, Workers routes | none | `zone_lockdowns`, `ip_access_rules`, `workers_routes` |

## Not managed

- The zone object, R2, members. Custom lists (referenced by name from rules, e.g. `$wpadmin_whiteslist`) and
  notification policies are in the [`account`](../account/) module.
- Worker scripts and their bindings: `workers_routes` only says which Worker runs where.
- IP Access rules owned by a user or by the account. They show in the zone's list; only zone-owned rules are
  managed here.
- Page Rules: the API refuses account-owned tokens (error 1011). Move them to cache, redirect or configuration
  rules, which `cache_rules_*` and `phase_rulesets` cover.
- Page Shield settings: no resource in provider 5.26.
- `development_mode`, read-only settings, and deprecated settings (`minify`, `mirage`, `mobile_redirect`,
  `tls_1_2_only`, `waf`).
- Content scanning by default (`manage_content_scanning = false`): 5.26 can't import it.
- `bot_preference_sync_enabled` and `cf_robots_variant` unless set: 5.26 doesn't read them back on import.

## Provider bugs

`cloudflare_bot_management` and `ai_bots_protection`. Any apply that writes this resource fails with:

```
Error: Provider produced inconsistent result after apply
... .ai_bots_protection: was cty.StringVal("block"), but now cty.StringVal("disabled").
```

The write reaches Cloudflare and every other attribute lands, but the provider's whole-object PUT leaves
`ai_bots_protection` on `disabled` and then errors because that is not what it planned. Two consequences: the
apply exits non-zero even though it worked, and the resource is left tainted, so the *next* plan wants to destroy
and recreate it. Seen on 5.26 against allangray.com.au and fidelity.com.au on 2026-09-30.

Recovery, in order:

```bash
curl -s -X PUT -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  --data '{"ai_bots_protection":"block"}' \
  "https://api.cloudflare.com/client/v4/zones/<zone_id>/bot_management"
terragrunt run -- untaint 'cloudflare_bot_management.this[0]'
terragrunt plan   # expect: No changes
```

The single-field PUT is accepted, so this is the provider's request shape, not an API restriction. Check
`ai_bots_protection` on the live zone after any apply that touched bot management, and untaint before the next
one or you will replace the resource instead of updating it.

## IPv4-only tokens

The client tokens are IP-allowlisted to jenkci1's IPv4 address, and the provider prefers IPv6. Until the allowlists
include jenkci1's IPv6, run Terragrunt through `scripts/tg-cf` (a throwaway local CONNECT proxy that only dials IPv4):

```bash
~/cf-dev/terraform-cloudflare/scripts/tg-cf plan
```
