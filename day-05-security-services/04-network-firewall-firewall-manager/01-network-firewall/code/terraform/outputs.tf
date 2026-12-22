output "firewall_arn" {
  description = "Network Firewall ARN"
  value       = aws_networkfirewall_firewall.this.arn
}

output "firewall_policy_arn" {
  description = "Firewall policy ARN"
  value       = aws_networkfirewall_firewall_policy.this.arn
}

output "firewall_attachment_id" {
  description = "Transit Gateway attachment created by the firewall"
  value       = local.firewall_attachment_id
}

output "tgw_route_tables" {
  description = "Pre-inspection (spokes + egress use this) and post-inspection (firewall uses this)"
  value = {
    pre_inspection  = aws_ec2_transit_gateway_route_table.pre_inspection.id
    post_inspection = aws_ec2_transit_gateway_route_table.post_inspection.id
  }
}

output "alert_log_group" {
  description = "Read this first when something is blocked"
  value       = aws_cloudwatch_log_group.alert.name
}

output "estimated_fixed_cost_usd_per_month" {
  description = "💰 Firewall endpoint hours only (Mumbai, $0.395/h, 730 h). Add $0.065/GB, Transit Gateway charges and logs."
  value       = length(var.availability_zone_ids) * 0.395 * 730
}
