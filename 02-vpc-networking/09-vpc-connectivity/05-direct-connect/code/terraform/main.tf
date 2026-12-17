# 2.9.5 Direct Connect: DX gateway + transit VIFs to the ShopFast TGW (REFERENCE CODE).
# Validated offline only. It needs REAL dxcon-... connection IDs (a physical port + cross-connect),
# so it was never applied. Creating VIFs on a real connection changes production routing.
# 💰 Port-hours are billed on the connections themselves (1 Gbps dedicated: $0.30/hour in Mumbai),
#    plus data transfer out per GB, plus $0.07/hour for the TGW's DX gateway attachment.

resource "aws_dx_gateway" "this" {
  name            = "${var.project}-dxgw"
  amazon_side_asn = var.dxgw_asn
}

# Associate the global DX gateway with the Mumbai TGW. allowed_prefixes = what the warehouse learns.
resource "aws_dx_gateway_association" "tgw" {
  dx_gateway_id         = aws_dx_gateway.this.id
  associated_gateway_id = var.transit_gateway_id
  allowed_prefixes      = var.allowed_prefixes
}

# One transit VIF per connection (one per DX location = high resiliency)
resource "aws_dx_transit_virtual_interface" "this" {
  for_each       = var.dx_connections
  connection_id  = each.value.connection_id
  dx_gateway_id  = aws_dx_gateway.this.id
  name           = "${var.project}-bhiwandi-transit-${each.key}"
  vlan           = each.value.vlan
  address_family = "ipv4"
  bgp_asn        = var.onprem_asn
  bgp_auth_key   = lookup(var.bgp_auth_keys, each.key, null)
  mtu            = 8500 # jumbo frames through to the TGW

  tags = { Name = "${var.project}-bhiwandi-transit-${each.key}" }
}

# ---- Monitoring: connection down, and light level (fibre health) --------------------------------
resource "aws_cloudwatch_metric_alarm" "connection_down" {
  for_each            = var.dx_connections
  alarm_name          = "${var.project}-dx-${each.key}-down"
  alarm_description   = "Direct Connect connection ${each.key} is DOWN. Traffic should be on the other link or the VPN backup."
  namespace           = "AWS/DX"
  metric_name         = "ConnectionState"
  dimensions          = { ConnectionId = each.value.connection_id }
  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = var.alarm_sns_topic_arn == "" ? [] : [var.alarm_sns_topic_arn]
}

resource "aws_cloudwatch_metric_alarm" "link_busy" {
  for_each            = var.dx_connections
  alarm_name          = "${var.project}-dx-${each.key}-over-50pct"
  alarm_description   = "Link above 50% of 1 Gbps for 15 minutes: one link could no longer carry everything if the other fails."
  namespace           = "AWS/DX"
  metric_name         = "ConnectionBpsEgress"
  dimensions          = { ConnectionId = each.value.connection_id }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 3
  threshold           = 500000000 # 50% of 1 Gbps
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_sns_topic_arn == "" ? [] : [var.alarm_sns_topic_arn]
}
