# ShopFast subnets: 3 tiers (public, app, data) x N AZs inside one VPC.
# Free to apply: subnets and VPCs cost nothing. No gateways or routes here
# (those come in lessons 2.4 and 2.5), so every subnet is private for now.

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = var.name }
}

# Every tier x AZ combination becomes one subnet, keyed like "app-a".
locals {
  subnets = merge([
    for tier, cfg in var.tiers : {
      for i, az in var.azs : "${tier}-${substr(az, -1, 1)}" => {
        tier = tier
        az   = az
        cidr = cfg.cidrs[i]
      }
    }
  ]...)
}

resource "aws_subnet" "this" {
  for_each = local.subnets

  vpc_id            = aws_vpc.this.id
  availability_zone = each.value.az
  cidr_block        = each.value.cidr

  # Public IPs cost $0.005/hour each. ALBs and NAT gateways get their own,
  # so no subnet needs to hand them out to every instance.
  map_public_ip_on_launch = false

  tags = {
    Name = "${var.name}-${each.key}"
    Tier = each.value.tier
  }
}

# Lock down the default security group: no rules = no traffic.
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-default-locked" }
}
