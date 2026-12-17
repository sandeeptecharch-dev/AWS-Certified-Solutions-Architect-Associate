output "transit_gateway_id" {
  description = "The hub."
  value       = aws_ec2_transit_gateway.hub.id
}

output "vpn_connection_id" {
  description = "The warehouse VPN."
  value       = aws_vpn_connection.warehouse.id
}

output "tunnel_outside_ips" {
  description = "AWS endpoints the warehouse router must connect to (two AZs)."
  value       = [aws_vpn_connection.warehouse.tunnel1_address, aws_vpn_connection.warehouse.tunnel2_address]
}

output "tunnel_inside_cidrs" {
  description = "The /30 link networks used for BGP inside each tunnel."
  value       = [aws_vpn_connection.warehouse.tunnel1_inside_cidr, aws_vpn_connection.warehouse.tunnel2_inside_cidr]
}

output "status_command" {
  description = "Check tunnel status (expect DOWN without a real router)."
  value       = "aws ec2 describe-vpn-connections --vpn-connection-ids ${aws_vpn_connection.warehouse.id} --query 'VpnConnections[0].VgwTelemetry[].[OutsideIpAddress,Status,StatusMessage]' --output text"
}

output "estimated_hourly_cost_usd" {
  description = "VPN + 2 TGW attachments, ap-south-1 list price."
  value       = (var.tunnel_bandwidth == "large" ? 0.60 : 0.05) + 2 * 0.07
}
