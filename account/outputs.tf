output "account_id" {
  description = "Cloudflare account ID."
  value       = local.account_id
}

output "list_ids" {
  description = "Custom list IDs keyed by list name."
  value       = { for name, l in cloudflare_list.this : name => l.id }
}

output "notification_policy_ids" {
  description = "Notification policy IDs keyed like var.notification_policies."
  value       = { for k, p in cloudflare_notification_policy.this : k => p.id }
}
