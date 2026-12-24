# account

Manages the account-level objects that zone configuration leans on: custom lists (the `$name` lists that WAF rules
refer to) and notification policies. The account itself is looked up, never created or changed.

One leaf per Cloudflare account, next to that account's [`zone`](../zone/) leaves.

## Usage (Terragrunt)

```hcl
terraform {
  source = "github.com/Veeps-Hosting/terraform-cloudflare//account?ref=1.7"

  extra_arguments "cloudflare_token" {
    commands = concat(get_terraform_commands_that_need_vars(), ["state", "show"])
    env_vars = { CLOUDFLARE_API_TOKEN = get_env("CLOUDFLARE_API_TOKEN_<CLIENT>") }
  }
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

inputs = {
  account_name   = "Example Pty Ltd" # or account_id, where the token can't read account settings
  adopt_existing = true              # first run on an account that already has these objects

  lists = {
    office = {
      description = "Office and VPN egress addresses"
      items = [
        { ip = "192.0.2.10", comment = "Head office" },
        { ip = "198.51.100.0/24", comment = "VPN" },
      ]
    }
  }

  notification_policies = {
    http_ddos = { name = "HTTP DDoS Attack", alert_type = "dos_attack_l7", emails = ["ops@example.com"] }
    waf       = { name = "WAF Security Events", alert_type = "clickhouse_alert_fw_anomaly", emails = ["ops@example.com"], filters = { zones = ["<zone id>"] } }
  }
}
```

The token needs Account Filter Lists and Notifications permissions, plus Account Settings read when the account is
looked up by name.

## Custom lists

- A zone rule refers to a list by name, as in `ip.src in $office`. Changing who a rule applies to is then a change
  to the list, and the rule stays as it is.
- `kind` is `ip` (addresses and CIDR ranges, the default) or `asn`. Hostname and redirect lists aren't handled.
- The module is authoritative for each list it manages: an entry added in the dashboard is removed on the next
  apply. Every item can carry a comment saying whose address it is.
- A list can't be deleted while a rule still refers to it, and a rule can't be saved before its list exists. Apply
  the account leaf before a zone leaf that starts using a new list, and after one that stops using an old one.
- The number of lists and of items depends on the plan.

### Large lists under Terragrunt

Terragrunt hands inputs to OpenTofu as environment variables, and Linux caps one variable at 128 KiB. A few thousand
list items pass that. Give the lists to the module as a variables file instead of an input:

```hcl
locals {
  lists = {
    for f in fileset("${get_terragrunt_dir()}/lists", "*.yaml") :
    trimsuffix(f, ".yaml") => yamldecode(file("${get_terragrunt_dir()}/lists/${f}"))
  }
}

generate "lists" {
  path              = "lists.auto.tfvars.json"
  if_exists         = "overwrite"
  disable_signature = true
  contents          = jsonencode({ lists = local.lists })
}
```

One YAML file per list (`kind`, `description`, `items`) also keeps a change to one list in one small diff.

## Notification policies

Each policy has a `name`, an `alert_type` and at least one destination: `emails`, `webhooks` or `pagerduty`. The
last two take the IDs of destinations that already exist; this module doesn't create them. `filters` narrows a
policy and its keys depend on the alert type, for example `zones`, or `product` and `limit` for a usage alert. Every
filter value is a list of strings.

## Adopting an existing account

Set `adopt_existing = true`. Lists are matched by name and policies by alert type and name, and each match gets an
import block. The first plan should read `N to import, 0 to add, 0 to change, 0 to destroy`; anything to add names
an input that matched nothing, and anything to change means an input differs from the account. Items are compared
in order, so keep Cloudflare's order when writing an existing list down.

## Not managed

Members, API tokens, billing, account-level rulesets, Workers scripts and KV, R2, Web Analytics sites, webhook and
PagerDuty destinations.
