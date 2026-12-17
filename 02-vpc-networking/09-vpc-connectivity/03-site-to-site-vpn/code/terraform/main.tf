# 2.9.3 Site-to-Site VPN from the Bhiwandi warehouse to a Transit Gateway.
# 💰 COSTS MONEY (ap-south-1): VPN connection $0.05/hour + TGW VPN attachment $0.07/hour
#    + TGW VPC attachment $0.07/hour ≈ $0.19/hour. "large" tunnels cost $0.60/hour instead of $0.05.
# Without a real router at customer_gateway_ip, both tunnels stay DOWN. That is expected in the lab.

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 2)
}

# ---- The prod VPC (app subnets + tiny TGW subnets in 2 AZs) --------------------------------
resource "aws_vpc" "prod" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.project}-prod" }
}

resource "aws_subnet" "app" {
  count             = 2
  vpc_id            = aws_vpc.prod.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 4, count.index + 1) # 10.0.16.0/20, 10.0.32.0/20
  availability_zone = local.azs[count.index]
  tags              = { Name = "${var.project}-prod-app-${local.azs[count.index]}", Tier = "app" }
}

resource "aws_subnet" "tgw" {
  count             = 2
  vpc_id            = aws_vpc.prod.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 12, 4080 + count.index) # 10.0.255.0/28, 10.0.255.16/28
  availability_zone = local.azs[count.index]
  tags              = { Name = "${var.project}-prod-tgw-${local.azs[count.index]}", Tier = "tgw" }
}

resource "aws_route_table" "app" {
  vpc_id = aws_vpc.prod.id
  tags   = { Name = "${var.project}-prod-app" }
}

resource "aws_route_table_association" "app" {
  count          = 2
  subnet_id      = aws_subnet.app[count.index].id
  route_table_id = aws_route_table.app.id
}

# ---- Transit Gateway with explicit routing --------------------------------------------------
resource "aws_ec2_transit_gateway" "hub" {
  description                     = "ShopFast hub (lab 2.9.3)"
  amazon_side_asn                 = var.tgw_asn
  default_route_table_association = "disable"
  default_route_table_propagation = "disable"
  vpn_ecmp_support                = "enable" # spread traffic over both tunnels (needs BGP)
  dns_support                     = "enable"
  tags                            = { Name = "${var.project}-tgw" }
}

resource "aws_ec2_transit_gateway_vpc_attachment" "prod" {
  transit_gateway_id                              = aws_ec2_transit_gateway.hub.id
  vpc_id                                          = aws_vpc.prod.id
  subnet_ids                                      = aws_subnet.tgw[*].id
  transit_gateway_default_route_table_association = false
  transit_gateway_default_route_table_propagation = false
  tags                                            = { Name = "${var.project}-att-prod" }
}

# ---- Warehouse side: customer gateway + VPN ------------------------------------------------
resource "aws_customer_gateway" "warehouse" {
  bgp_asn    = var.customer_gateway_asn
  ip_address = var.customer_gateway_ip
  type       = "ipsec.1"
  tags       = { Name = "${var.project}-bhiwandi-router-1" }
}

resource "aws_cloudwatch_log_group" "vpn" {
  name              = "/shopfast/vpn/${var.project}"
  retention_in_days = var.log_retention_days
}

resource "aws_vpn_connection" "warehouse" {
  customer_gateway_id   = aws_customer_gateway.warehouse.id
  transit_gateway_id    = aws_ec2_transit_gateway.hub.id
  type                  = "ipsec.1"
  static_routes_only    = false                # BGP: automatic failover between tunnels + ECMP
  tunnel_bandwidth      = var.tunnel_bandwidth # "large" = 5 Gbps tunnels (TGW only)
  preshared_key_storage = "SecretsManager"     # PSKs kept in Secrets Manager, not in plain API output

  # Tunnel 1: hardened IKE/IPsec settings
  tunnel1_ike_versions                 = ["ikev2"]
  tunnel1_phase1_encryption_algorithms = ["AES256"]
  tunnel1_phase1_integrity_algorithms  = ["SHA2-256"]
  tunnel1_phase1_dh_group_numbers      = [14]
  tunnel1_phase2_encryption_algorithms = ["AES256"]
  tunnel1_phase2_integrity_algorithms  = ["SHA2-256"]
  tunnel1_phase2_dh_group_numbers      = [14]
  tunnel1_dpd_timeout_action           = "restart"
  tunnel1_startup_action               = "start" # AWS starts IKE (useful if the router is behind NAT)
  tunnel1_log_options {
    cloudwatch_log_options {
      log_enabled       = true
      log_group_arn     = aws_cloudwatch_log_group.vpn.arn
      log_output_format = "json"
    }
  }

  # Tunnel 2: the same. Configure BOTH on the router (AWS maintains them one at a time).
  tunnel2_ike_versions                 = ["ikev2"]
  tunnel2_phase1_encryption_algorithms = ["AES256"]
  tunnel2_phase1_integrity_algorithms  = ["SHA2-256"]
  tunnel2_phase1_dh_group_numbers      = [14]
  tunnel2_phase2_encryption_algorithms = ["AES256"]
  tunnel2_phase2_integrity_algorithms  = ["SHA2-256"]
  tunnel2_phase2_dh_group_numbers      = [14]
  tunnel2_dpd_timeout_action           = "restart"
  tunnel2_startup_action               = "start"
  tunnel2_log_options {
    cloudwatch_log_options {
      log_enabled       = true
      log_group_arn     = aws_cloudwatch_log_group.vpn.arn
      log_output_format = "json"
    }
  }

  tags = { Name = "${var.project}-bhiwandi-vpn-1" }
}

# ---- TGW routing: prod learns the warehouse; the warehouse learns prod only --------------
resource "aws_ec2_transit_gateway_route_table" "prod" {
  transit_gateway_id = aws_ec2_transit_gateway.hub.id
  tags               = { Name = "${var.project}-rt-prod" }
}

resource "aws_ec2_transit_gateway_route_table" "onprem" {
  transit_gateway_id = aws_ec2_transit_gateway.hub.id
  tags               = { Name = "${var.project}-rt-onprem" }
}

resource "aws_ec2_transit_gateway_route_table_association" "prod" {
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.prod.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.prod.id
}

resource "aws_ec2_transit_gateway_route_table_association" "vpn" {
  transit_gateway_attachment_id  = aws_vpn_connection.warehouse.transit_gateway_attachment_id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.onprem.id
}

# BGP routes from the warehouse (172.20.0.0/16) appear in rt-prod once the tunnels are UP
resource "aws_ec2_transit_gateway_route_table_propagation" "vpn_to_prod" {
  transit_gateway_attachment_id  = aws_vpn_connection.warehouse.transit_gateway_attachment_id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.prod.id
}

# The prod VPC CIDR is advertised to the warehouse over BGP
resource "aws_ec2_transit_gateway_route_table_propagation" "prod_to_onprem" {
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.prod.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.onprem.id
}

# VPC side: warehouse traffic goes to the TGW
resource "aws_route" "to_warehouse" {
  route_table_id         = aws_route_table.app.id
  destination_cidr_block = var.onprem_cidr
  transit_gateway_id     = aws_ec2_transit_gateway.hub.id
  depends_on             = [aws_ec2_transit_gateway_vpc_attachment.prod]
}

# Only the warehouse may reach the app tier, and only on HTTPS (stock sync API)
resource "aws_security_group" "stock_sync" {
  name        = "${var.project}-stock-sync"
  description = "Stock sync API: HTTPS from the warehouse only"
  vpc_id      = aws_vpc.prod.id
  tags        = { Name = "${var.project}-stock-sync" }
}

resource "aws_vpc_security_group_ingress_rule" "warehouse_https" {
  security_group_id = aws_security_group.stock_sync.id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = var.onprem_cidr
  description       = "HTTPS from Bhiwandi warehouse"
}

# ---- Alarms: one per tunnel (TunnelState 1 = UP, 0 = DOWN) ---------------------------------
resource "aws_cloudwatch_metric_alarm" "tunnel_down" {
  for_each = {
    tunnel1 = aws_vpn_connection.warehouse.tunnel1_address
    tunnel2 = aws_vpn_connection.warehouse.tunnel2_address
  }
  alarm_name          = "${var.project}-vpn-${each.key}-down"
  alarm_description   = "VPN ${each.key} (${each.value}) to the Bhiwandi warehouse is DOWN."
  namespace           = "AWS/VPN"
  metric_name         = "TunnelState"
  dimensions          = { VpnId = aws_vpn_connection.warehouse.id, TunnelIpAddress = each.value }
  statistic           = "Minimum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = var.alarm_sns_topic_arn == "" ? [] : [var.alarm_sns_topic_arn]
}
