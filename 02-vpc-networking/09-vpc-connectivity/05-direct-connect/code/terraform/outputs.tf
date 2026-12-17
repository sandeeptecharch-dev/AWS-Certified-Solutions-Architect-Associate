output "dx_gateway_id" {
  description = "Global DX gateway ID."
  value       = aws_dx_gateway.this.id
}

output "transit_vif_ids" {
  description = "Transit VIF IDs per connection."
  value       = { for k, v in aws_dx_transit_virtual_interface.this : k => v.id }
}

output "bgp_peering_info" {
  description = "Give these to the warehouse network team (Amazon and customer /30 addresses)."
  value = { for k, v in aws_dx_transit_virtual_interface.this : k => {
    amazon_address   = v.amazon_address
    customer_address = v.customer_address
    vlan             = v.vlan
    aws_device       = v.aws_device
  } }
}
