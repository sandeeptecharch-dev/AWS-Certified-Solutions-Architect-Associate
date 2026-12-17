output "vpc_id" {
  description = "VPC ID"
  value       = aws_vpc.this.id
}

output "subnet_ids_by_tier" {
  description = "Subnet IDs grouped by tier, e.g. pass app subnets to an ECS service"
  value = {
    for tier in keys(var.tiers) : tier => [
      for k, s in aws_subnet.this : s.id if local.subnets[k].tier == tier
    ]
  }
}

output "subnet_cidrs" {
  description = "Map of subnet key to CIDR"
  value       = { for k, s in aws_subnet.this : k => s.cidr_block }
}
