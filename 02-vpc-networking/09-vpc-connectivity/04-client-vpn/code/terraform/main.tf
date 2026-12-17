# 2.9.4 AWS Client VPN for ShopFast staff (REFERENCE CODE: validated offline, never deployed).
# Needs: an ACM server certificate and an IAM SAML provider (IAM Identity Center or Okta).
# 💰 COSTS MONEY (ap-south-1): $0.15/hour per subnet association + $0.05/hour per connected user.
#    2 associations ≈ $219/month before anyone connects.

data "aws_vpc" "this" {
  id = var.vpc_id
}

resource "aws_cloudwatch_log_group" "cvpn" {
  name              = "/shopfast/client-vpn"
  retention_in_days = var.log_retention_days
}

resource "aws_cloudwatch_log_stream" "cvpn" {
  name           = "connections"
  log_group_name = aws_cloudwatch_log_group.cvpn.name
}

# SG on the endpoint's ENIs: what VPN traffic may reach inside AWS (least privilege)
resource "aws_security_group" "cvpn" {
  name        = "${var.project}-client-vpn"
  description = "Client VPN endpoint ENIs: outbound only to allowed ports"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.project}-client-vpn" }
}

resource "aws_vpc_security_group_egress_rule" "allowed" {
  for_each          = toset([for p in var.allowed_ports : tostring(p)])
  security_group_id = aws_security_group.cvpn.id
  ip_protocol       = "tcp"
  from_port         = tonumber(each.value)
  to_port           = tonumber(each.value)
  cidr_ipv4         = "10.0.0.0/8"
  description       = "VPN users to ShopFast VPCs on port ${each.value}"
}

resource "aws_vpc_security_group_egress_rule" "dns" {
  security_group_id = aws_security_group.cvpn.id
  ip_protocol       = "udp"
  from_port         = 53
  to_port           = 53
  cidr_ipv4         = data.aws_vpc.this.cidr_block
  description       = "DNS to the VPC resolver"
}

resource "aws_ec2_client_vpn_endpoint" "staff" {
  description            = "ShopFast staff VPN"
  client_cidr_block      = var.client_cidr
  server_certificate_arn = var.server_certificate_arn
  split_tunnel           = true # only AWS-bound traffic goes through the VPN
  session_timeout_hours  = var.session_timeout_hours
  vpc_id                 = var.vpc_id
  security_group_ids     = [aws_security_group.cvpn.id]
  transport_protocol     = "udp"
  vpn_port               = 443
  dns_servers            = [cidrhost(data.aws_vpc.this.cidr_block, 2)] # the VPC's Amazon DNS (base + 2)
  self_service_portal    = var.self_service_saml_provider_arn == "" ? "disabled" : "enabled"

  authentication_options {
    type                           = "federated-authentication"
    saml_provider_arn              = var.saml_provider_arn
    self_service_saml_provider_arn = var.self_service_saml_provider_arn == "" ? null : var.self_service_saml_provider_arn
  }

  connection_log_options {
    enabled               = true
    cloudwatch_log_group  = aws_cloudwatch_log_group.cvpn.name
    cloudwatch_log_stream = aws_cloudwatch_log_stream.cvpn.name
  }

  client_login_banner_options {
    enabled     = true
    banner_text = "ShopFast internal network. Access is logged. Authorised staff only."
  }

  tags = { Name = "${var.project}-staff-vpn" }
}

# One association per AZ (HA). Each one bills $0.15/hour.
resource "aws_ec2_client_vpn_network_association" "this" {
  for_each               = toset(var.association_subnet_ids)
  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.staff.id
  subnet_id              = each.value
}

# Group-based authorization: flatten group -> cidrs into one rule per pair
locals {
  auth_pairs = merge([
    for name, r in var.authorization_rules : {
      for cidr in r.cidrs : "${name}:${cidr}" => { group_id = r.group_id, cidr = cidr, name = name }
    }
  ]...)

  route_pairs = {
    for pair in setproduct(var.routed_cidrs, var.association_subnet_ids) : "${pair[0]}:${pair[1]}" => {
      cidr = pair[0], subnet = pair[1]
    }
  }
}

resource "aws_ec2_client_vpn_authorization_rule" "this" {
  for_each               = local.auth_pairs
  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.staff.id
  target_network_cidr    = each.value.cidr
  access_group_id        = each.value.group_id
  description            = "${each.value.name} -> ${each.value.cidr}"
}

# Routes beyond the local VPC (for example staging through the TGW), one per association subnet
resource "aws_ec2_client_vpn_route" "this" {
  for_each               = local.route_pairs
  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.staff.id
  destination_cidr_block = each.value.cidr
  target_vpc_subnet_id   = each.value.subnet
  description            = "To ${each.value.cidr}"

  depends_on = [aws_ec2_client_vpn_network_association.this]
}

# ---- Monitoring -------------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "auth_failures" {
  alarm_name          = "${var.project}-client-vpn-auth-failures"
  alarm_description   = "Many failed VPN logins: possible password spraying or a broken IdP."
  namespace           = "AWS/ClientVPN"
  metric_name         = "AuthenticationFailures"
  dimensions          = { Endpoint = aws_ec2_client_vpn_endpoint.staff.id }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 20
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
}
