output "transit_gateway_id" {
  description = "The hub."
  value       = aws_ec2_transit_gateway.hub.id
}

output "attachment_ids" {
  description = "VPC attachment IDs (each one bills $0.07/hour)."
  value       = { for k, v in aws_ec2_transit_gateway_vpc_attachment.this : k => v.id }
}

output "route_table_ids" {
  description = "TGW route tables per segment."
  value       = { for k, v in aws_ec2_transit_gateway_route_table.this : k => v.id }
}

output "test_eni_ids" {
  description = "Test ENIs for Reachability Analyzer."
  value       = { for k, v in aws_network_interface.test : k => v.id }
}

output "estimated_monthly_cost_usd" {
  description = "Attachment hours only (ap-south-1 list price), before data processing."
  value       = length(var.vpcs) * 0.07 * 730
}

output "show_routes_command" {
  description = "See what each segment has learned."
  value       = join("\n", [for k, v in aws_ec2_transit_gateway_route_table.this : "aws ec2 search-transit-gateway-routes --transit-gateway-route-table-id ${v.id} --filters Name=state,Values=active,blackhole --query 'Routes[].[DestinationCidrBlock,Type,State]' --output text   # ${k}"])
}
