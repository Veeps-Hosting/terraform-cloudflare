output "zone_id" {
  description = "Cloudflare zone ID."
  value       = local.zone_id
}

output "dns_record_ids" {
  description = "DNS record IDs keyed like var.dns_records."
  value       = { for k, r in cloudflare_dns_record.this : k => r.id }
}

output "custom_firewall_ruleset_id" {
  description = "ID of the http_request_firewall_custom entrypoint ruleset, or null."
  value       = one(cloudflare_ruleset.custom_firewall[*].id)
}

output "rate_limit_ruleset_id" {
  description = "ID of the http_ratelimit entrypoint ruleset, or null."
  value       = one(cloudflare_ruleset.rate_limit[*].id)
}

output "origin_secret_ruleset_id" {
  description = "ID of the http_request_late_transform entrypoint ruleset, or null."
  value       = one(cloudflare_ruleset.origin_secret[*].id)
}

output "managed_waf_ruleset_id" {
  description = "ID of the http_request_firewall_managed entrypoint ruleset, or null."
  value       = one(cloudflare_ruleset.managed_waf[*].id)
}

output "cache_ruleset_id" {
  description = "ID of the http_request_cache_settings entrypoint ruleset, or null."
  value       = one(cloudflare_ruleset.cache[*].id)
}

output "phase_ruleset_ids" {
  description = "Entrypoint ruleset IDs keyed by phase, for var.phase_rulesets."
  value       = { for phase, r in cloudflare_ruleset.phase : phase => r.id }
}

output "zone_lockdown_ids" {
  description = "Zone Lockdown rule IDs keyed like var.zone_lockdowns."
  value       = { for k, r in cloudflare_zone_lockdown.this : k => r.id }
}

output "ip_access_rule_ids" {
  description = "IP Access rule IDs keyed like var.ip_access_rules."
  value       = { for k, r in cloudflare_access_rule.this : k => r.id }
}

output "workers_route_ids" {
  description = "Workers route IDs keyed like var.workers_routes."
  value       = { for k, r in cloudflare_workers_route.this : k => r.id }
}
