output "sg_audit_policy_id" {
  description = "Use with: aws fms list-compliance-status --policy-id"
  value       = one(aws_fms_policy.sg_audit[*].id)
}

output "network_firewall_policy_id" {
  description = "Use with: aws fms list-compliance-status --policy-id"
  value       = one(aws_fms_policy.network_firewall[*].id)
}

output "policy_cost_usd_per_month" {
  description = "💰 Policy fee only ($100 each, this Region). Firewall endpoints and AWS Config are extra."
  value       = 100 * ((var.enable_sg_audit ? 1 : 0) + (var.enable_network_firewall ? 1 : 0))
}
