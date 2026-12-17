output "vpc_id" {
  value = aws_vpc.this.id
}

output "nat_mode" {
  value = var.nat_mode
}

output "nat_gateway_ids" {
  description = "NAT IDs by AZ key (zonal) or 'regional'"
  value = merge(
    { for k, n in aws_nat_gateway.zonal : k => n.id },
    { for n in aws_nat_gateway.regional : "regional" => n.id }
  )
}

output "nat_public_ips" {
  description = "Give these to partners to allow-list (zonal). Regional automatic IPs: see the console or describe-nat-gateways."
  value       = { for k, e in aws_eip.nat : k => e.public_ip }
}

output "app_route_targets" {
  description = "Which NAT each AZ's app subnet uses. Two AZs on one NAT = single point of failure."
  value       = local.nat_for_az
}

output "test_instance_ids" {
  value = { for k, i in aws_instance.test : k => i.id }
}
