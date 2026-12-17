# 2.9.1 VPC peering lab: three VPCs, peered as a chain prod <-> shared <-> payments.
# 💰 Everything here is free (VPCs, subnets, route tables, peerings, unattached ENIs).
#    Reachability Analyzer runs (outputs show the commands) cost $0.10 each.

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  az = data.aws_availability_zones.available.names[0]
}

# ---- One VPC, one app subnet and one route table per entry in var.vpcs -------------------
resource "aws_vpc" "this" {
  for_each             = var.vpcs
  cidr_block           = each.value.cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.project}-${each.key}" }
}

resource "aws_subnet" "app" {
  for_each          = var.vpcs
  vpc_id            = aws_vpc.this[each.key].id
  cidr_block        = cidrsubnet(each.value.cidr, 4, 1) # x.x.16.0/20, the app tier from lesson 2.1
  availability_zone = local.az
  tags              = { Name = "${var.project}-${each.key}-app-a", Tier = "app" }
}

resource "aws_route_table" "this" {
  for_each = var.vpcs
  vpc_id   = aws_vpc.this[each.key].id
  tags     = { Name = "${var.project}-${each.key}-app" }
}

resource "aws_route_table_association" "app" {
  for_each       = var.vpcs
  subnet_id      = aws_subnet.app[each.key].id
  route_table_id = aws_route_table.this[each.key].id
}

# ---- Peerings (same account + same Region, so auto_accept works) -------------------------
resource "aws_vpc_peering_connection" "this" {
  for_each    = var.peerings
  vpc_id      = aws_vpc.this[each.value.a].id # requester
  peer_vpc_id = aws_vpc.this[each.value.b].id # accepter
  auto_accept = true
  tags        = { Name = "pcx-${each.key}" }
}

# Let each side resolve the other's public DNS names to private IPs (e.g. an RDS endpoint).
resource "aws_vpc_peering_connection_options" "this" {
  for_each                  = var.peerings
  vpc_peering_connection_id = aws_vpc_peering_connection.this[each.key].id

  requester {
    allow_remote_vpc_dns_resolution = true
  }
  accepter {
    allow_remote_vpc_dns_resolution = true
  }
}

# ---- Routes on BOTH sides (forgetting one side is the #1 peering mistake) ---------------
resource "aws_route" "a_to_b" {
  for_each                  = var.peerings
  route_table_id            = aws_route_table.this[each.value.a].id
  destination_cidr_block    = var.vpcs[each.value.b].cidr
  vpc_peering_connection_id = aws_vpc_peering_connection.this[each.key].id
}

resource "aws_route" "b_to_a" {
  for_each                  = var.peerings
  route_table_id            = aws_route_table.this[each.value.b].id
  destination_cidr_block    = var.vpcs[each.value.a].cidr
  vpc_peering_connection_id = aws_vpc_peering_connection.this[each.key].id
}

# ---- Test targets: SG allowing HTTPS + ICMP from ShopFast ranges, one free ENI per VPC ---
resource "aws_security_group" "test" {
  for_each    = var.create_test_enis ? var.vpcs : {}
  name        = "${var.project}-${each.key}-test"
  description = "Lab 2.9.1 test ENI: HTTPS and ping from 10.0.0.0/8"
  vpc_id      = aws_vpc.this[each.key].id
  tags        = { Name = "${var.project}-${each.key}-test" }
}

resource "aws_vpc_security_group_ingress_rule" "https" {
  for_each          = aws_security_group.test
  security_group_id = each.value.id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "10.0.0.0/8"
  description       = "HTTPS from ShopFast VPCs"
}

resource "aws_vpc_security_group_ingress_rule" "icmp" {
  for_each          = aws_security_group.test
  security_group_id = each.value.id
  ip_protocol       = "icmp"
  from_port         = -1
  to_port           = -1
  cidr_ipv4         = "10.0.0.0/8"
  description       = "Ping from ShopFast VPCs"
}

resource "aws_vpc_security_group_egress_rule" "all" {
  for_each          = aws_security_group.test
  security_group_id = each.value.id
  ip_protocol       = "-1"
  cidr_ipv4         = "10.0.0.0/8"
  description       = "Out to ShopFast VPCs only"
}

resource "aws_network_interface" "test" {
  for_each        = aws_security_group.test
  subnet_id       = aws_subnet.app[each.key].id
  security_groups = [each.value.id]
  description     = "Reachability Analyzer test target (${each.key})"
  tags            = { Name = "${var.project}-${each.key}-test-eni" }
}
