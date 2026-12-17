output "client_vpn_endpoint_id" {
  description = "Endpoint ID."
  value       = aws_ec2_client_vpn_endpoint.staff.id
}

output "client_vpn_dns_name" {
  description = "DNS name clients connect to."
  value       = aws_ec2_client_vpn_endpoint.staff.dns_name
}

output "self_service_portal_url" {
  description = "Portal where staff download the client and profile (if enabled)."
  value       = aws_ec2_client_vpn_endpoint.staff.self_service_portal_url
}

output "estimated_fixed_monthly_cost_usd" {
  description = "Associations only (ap-south-1). Add $0.05 per connected user-hour."
  value       = length(var.association_subnet_ids) * 0.15 * 730
}
