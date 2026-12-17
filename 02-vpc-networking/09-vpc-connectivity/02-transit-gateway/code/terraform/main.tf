# 2.9.2 Transit Gateway hub with prod / non-prod / shared segmentation.
# 💰 COSTS MONEY: each VPC attachment is $0.07/hour in ap-south-1 (3 attachments ≈ $0.21/hour, ~$153/month)
#    + $0.02 per GB processed. The TGW itself, route tables, VPCs and unattached ENIs are free.
#    Run `terraform destroy` the same day.

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, var.az_count)

  # vpc key + AZ index -> subnet definitions
  subnets = merge([
    for k, v in var.vpcs : {
      for i, az in local.azs : "${k}-${i}" => {
        vpc      = k
        az       = az
        app_cidr = cidrsubnet(v.cidr, 4, i + 1)     # x.x.16.0/20, x.x.32.0/20 ... (app tier, lesson 2.1)
        tgw_cidr = cidrsubnet(v.cidr, 12, 4080 + i) # x.x.255.0/28, x.x.255.16/28 ... (tiny TGW subnets)
      }
    }
  ]...)

  segments = toset(["prod", "nonprod", "shared"])

  propagation_pairs = merge([
    for seg, list in var.propagations : { for vpc in list : "${seg}:${vpc}" => { rt = seg, vpc = vpc } }
  ]...)

  blackhole_pairs = merge([
    for seg, list in var.blackholes : { for cidr in list : "${seg}:${cidr}" => { rt = seg, cidr = cidr } }
  ]...)
}

# ---- Spoke VPCs ----------------------------------------------------------------------------
resource "aws_vpc" "this" {
  for_each             = var.vpcs
  cidr_block           = each.value.cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.project}-${each.key}", Segment = each.value.segment }
}

resource "aws_subnet" "app" {
  for_each          = local.subnets
  vpc_id            = aws_vpc.this[each.value.vpc].id
  cidr_block        = each.value.app_cidr
  availability_zone = each.value.az
  tags              = { Name = "${var.project}-${each.value.vpc}-app-${each.value.az}", Tier = "app" }
}

resource "aws_subnet" "tgw" {
  for_each          = local.subnets
  vpc_id            = aws_vpc.this[each.value.vpc].id
  cidr_block        = each.value.tgw_cidr
  availability_zone = each.value.az
  tags              = { Name = "${var.project}-${each.value.vpc}-tgw-${each.value.az}", Tier = "tgw" }
}

resource "aws_route_table" "app" {
  for_each = var.vpcs
  vpc_id   = aws_vpc.this[each.key].id
  tags     = { Name = "${var.project}-${each.key}-app" }
}

resource "aws_route_table_association" "app" {
  for_each       = local.subnets
  subnet_id      = aws_subnet.app[each.key].id
  route_table_id = aws_route_table.app[each.value.vpc].id
}

# ---- Transit Gateway: defaults OFF so nothing talks until we say so ------------------------
resource "aws_ec2_transit_gateway" "hub" {
  description                     = "ShopFast hub (lab 2.9.2)"
  amazon_side_asn                 = 64512
  default_route_table_association = "disable"
  default_route_table_propagation = "disable"
  dns_support                     = "enable"
  vpn_ecmp_support                = "enable"
  auto_accept_shared_attachments  = "disable"
  tags                            = { Name = "${var.project}-tgw" }
}

resource "aws_ec2_transit_gateway_vpc_attachment" "this" {
  for_each           = var.vpcs
  transit_gateway_id = aws_ec2_transit_gateway.hub.id
  vpc_id             = aws_vpc.this[each.key].id
  subnet_ids         = [for k, s in local.subnets : aws_subnet.tgw[k].id if s.vpc == each.key]
  dns_support        = "enable"

  # Explicit routing below; never fall back to the default route table.
  transit_gateway_default_route_table_association = false
  transit_gateway_default_route_table_propagation = false

  tags = { Name = "${var.project}-att-${each.key}" }
}

resource "aws_ec2_transit_gateway_route_table" "this" {
  for_each           = local.segments
  transit_gateway_id = aws_ec2_transit_gateway.hub.id
  tags               = { Name = "${var.project}-rt-${each.key}" }
}

# Association: each attachment READS exactly one route table (its segment)
resource "aws_ec2_transit_gateway_route_table_association" "this" {
  for_each                       = var.vpcs
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.this[each.key].id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.this[each.value.segment].id
}

# Propagation: which route tables LEARN each VPC's CIDR
resource "aws_ec2_transit_gateway_route_table_propagation" "this" {
  for_each                       = local.propagation_pairs
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.this[each.value.vpc].id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.this[each.value.rt].id
}

resource "aws_ec2_transit_gateway_route" "blackhole" {
  for_each                       = local.blackhole_pairs
  destination_cidr_block         = each.value.cidr
  blackhole                      = true
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.this[each.value.rt].id
}

# ---- VPC side: send all ShopFast ranges to the TGW ----------------------------------------
resource "aws_route" "to_tgw" {
  for_each               = var.vpcs
  route_table_id         = aws_route_table.app[each.key].id
  destination_cidr_block = var.supernet
  transit_gateway_id     = aws_ec2_transit_gateway.hub.id

  depends_on = [aws_ec2_transit_gateway_vpc_attachment.this]
}

# ---- Test targets for Reachability Analyzer ------------------------------------------------
resource "aws_security_group" "test" {
  for_each    = var.create_test_enis ? var.vpcs : {}
  name        = "${var.project}-${each.key}-test"
  description = "Lab 2.9.2 test ENI: HTTPS from 10.0.0.0/8"
  vpc_id      = aws_vpc.this[each.key].id
  tags        = { Name = "${var.project}-${each.key}-test" }
}

resource "aws_vpc_security_group_ingress_rule" "https" {
  for_each          = aws_security_group.test
  security_group_id = each.value.id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = var.supernet
  description       = "HTTPS from ShopFast VPCs"
}

resource "aws_vpc_security_group_egress_rule" "https" {
  for_each          = aws_security_group.test
  security_group_id = each.value.id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = var.supernet
  description       = "HTTPS to ShopFast VPCs"
}

resource "aws_network_interface" "test" {
  for_each        = aws_security_group.test
  subnet_id       = aws_subnet.app["${each.key}-0"].id
  security_groups = [each.value.id]
  description     = "Reachability Analyzer test target (${each.key})"
  tags            = { Name = "${var.project}-${each.key}-test-eni" }
}

# ---- Monitoring: packets dropped because no route / blackhole ------------------------------
resource "aws_cloudwatch_metric_alarm" "no_route" {
  alarm_name          = "${var.project}-tgw-packet-drop-no-route"
  alarm_description   = "Packets dropped by the TGW because no route matched (missing propagation or route)."
  namespace           = "AWS/TransitGateway"
  metric_name         = "PacketDropCountNoRoute"
  dimensions          = { TransitGateway = aws_ec2_transit_gateway.hub.id }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_sns_topic_arn == "" ? [] : [var.alarm_sns_topic_arn]
}

resource "aws_cloudwatch_metric_alarm" "blackhole" {
  alarm_name          = "${var.project}-tgw-packet-drop-blackhole"
  alarm_description   = "Someone tried to reach a blackholed range (for example dev -> prod)."
  namespace           = "AWS/TransitGateway"
  metric_name         = "PacketDropCountBlackhole"
  dimensions          = { TransitGateway = aws_ec2_transit_gateway.hub.id }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_sns_topic_arn == "" ? [] : [var.alarm_sns_topic_arn]
}
