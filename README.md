# terraform-cloudflare

Reusable Terraform modules for Cloudflare, driven by Terragrunt from jenkci1.

| Module | Purpose |
|---|---|
| [`zone`](zone/) | One zone's settings, DNS, WAF, rate limits, cache rules, bot management, SSL, health checks, Zone Lockdown, IP Access rules and Workers routes. |
| [`account`](account/) | One account's custom lists (the `$name` lists that zone rules refer to) and notification policies. |

| Script | Purpose |
|---|---|
| [`scripts/tg-cf`](scripts/tg-cf) | Runs `terragrunt` with HTTPS egress forced onto IPv4, for IP-allowlisted tokens. |

Requires OpenTofu >= 1.12.0 and provider `cloudflare/cloudflare ~> 5.26`. Pin a tag in leaves: `//zone?ref=1.7`.
