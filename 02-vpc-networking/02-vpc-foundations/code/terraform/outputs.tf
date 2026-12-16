output "vpc_id" {
  description = "VPC ID"
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "VPC CIDR block"
  value       = aws_vpc.this.cidr_block
}

output "azs" {
  description = "Availability Zones used"
  value       = local.azs
}

output "public_subnet_ids" {
  description = "Public subnets (ALB, NAT)"
  value       = aws_subnet.public[*].id
}

output "app_subnet_ids" {
  description = "Private app subnets (ECS/EKS, Lambda in VPC)"
  value       = aws_subnet.app[*].id
}

output "data_subnet_ids" {
  description = "Private data subnets (Aurora, ElastiCache): use for DB subnet groups"
  value       = aws_subnet.data[*].id
}

output "nat_public_ips" {
  description = "Public IPs of NAT gateways: give these to partners who allow-list ShopFast"
  value       = aws_eip.nat[*].public_ip
}
