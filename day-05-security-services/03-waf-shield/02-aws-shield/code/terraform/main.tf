# ShopFast DDoS-resilient edge.
#   Part A (free): only CloudFront may talk to the ALB = attackers can't walk around WAF and Shield
#   Part B (💰 only if you already pay for Shield Advanced): protections, health check, SRT contacts
# 💰 Part A: 4 alarms x $0.10/month. Nothing else.
# 💰 Part B: needs the Shield Advanced subscription ($3,000/month, 1-YEAR commitment) + data transfer fees
#    + a Route 53 health check (from $0.50/month). On purpose there is NO aws_shield_subscription here.

locals {
  name       = "${var.project}-${var.environment}"
  use_shield = length(var.shield_advanced_resources) > 0
}

# ---------------------------------------------------------------------------
# Part A1. Network lock: the ALB accepts port 443 only from CloudFront's origin-facing IP ranges
# ---------------------------------------------------------------------------
data "aws_ec2_managed_prefix_list" "cloudfront" {
  name = "com.amazonaws.global.cloudfront.origin-facing"
}

# ⚠️ This one rule counts as 55 rules toward the default limit of 60 rules per security group.
resource "aws_vpc_security_group_ingress_rule" "from_cloudfront" {
  security_group_id = var.alb_security_group_id
  description       = "HTTPS from CloudFront edge servers only"
  prefix_list_id    = data.aws_ec2_managed_prefix_list.cloudfront.id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

# ---------------------------------------------------------------------------
# Part A2. Application lock: the prefix list is shared by ALL CloudFront customers,
# so the ALB also checks a secret header that only OUR distribution adds.
# ---------------------------------------------------------------------------
resource "aws_lb_listener_rule" "from_our_distribution" {
  listener_arn = var.alb_https_listener_arn
  priority     = 10

  condition {
    http_header {
      http_header_name = "X-Origin-Verify"
      values           = var.origin_verify_values # two values during rotation: old + new
    }
  }

  action {
    type             = "forward"
    target_group_arn = var.target_group_arn
  }

  tags = { Name = "${local.name}-origin-verify" }
}

# ---------------------------------------------------------------------------
# Part A3. Alarms: is the shop hurting?
# ---------------------------------------------------------------------------
resource "aws_sns_topic" "ddos_alerts" {
  name = "${local.name}-ddos-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.ddos_alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

locals {
  alb_alarms = {
    slow-responses = {
      metric = "TargetResponseTime", statistic = null, extended = "p95", threshold = 2,
      text   = "p95 response time above 2 seconds for 3 minutes"
    }
    target-5xx = {
      metric = "HTTPCode_Target_5XX_Count", statistic = "Sum", extended = null, threshold = 100,
      text   = "More than 100 application errors per minute for 3 minutes"
    }
    alb-5xx = {
      metric = "HTTPCode_ELB_5XX_Count", statistic = "Sum", extended = null, threshold = 100,
      text   = "The load balancer itself returns 5xx: no healthy or free targets"
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "alb" {
  for_each            = local.alb_alarms
  alarm_name          = "${local.name}-${each.key}"
  alarm_description   = each.value.text
  namespace           = "AWS/ApplicationELB"
  metric_name         = each.value.metric
  statistic           = each.value.statistic
  extended_statistic  = each.value.extended
  dimensions          = { LoadBalancer = var.alb_arn_suffix }
  period              = 60
  evaluation_periods  = 3
  threshold           = each.value.threshold
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.ddos_alerts.arn]
}

resource "aws_cloudwatch_metric_alarm" "requests_per_target" {
  alarm_name          = "${local.name}-requests-per-target"
  alarm_description   = "One target gets far more traffic than normal: request flood or a very good sale"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "RequestCountPerTarget"
  statistic           = "Sum"
  dimensions          = { TargetGroup = regex("targetgroup/.+$", var.target_group_arn) }
  period              = 60
  evaluation_periods  = 3
  threshold           = var.requests_per_target_alarm
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.ddos_alerts.arn]
}

# ---------------------------------------------------------------------------
# Part B. Shield Advanced protections (created only when shield_advanced_resources is not empty)
# ---------------------------------------------------------------------------
resource "aws_shield_protection" "this" {
  for_each     = var.shield_advanced_resources
  name         = "${local.name}-${each.key}"
  resource_arn = each.value
}

# Treat all of ShopFast's protected resources as one application for detection
resource "aws_shield_protection_group" "all" {
  count               = local.use_shield ? 1 : 0
  protection_group_id = "${local.name}-all"
  aggregation         = "MAX"
  pattern             = "ALL"
  depends_on          = [aws_shield_protection.this]
}

# Health-based detection: "is the shop healthy?" comes from the slow-responses alarm above.
# Our origin accepts only CloudFront, so Route 53 checkers can't call it directly; an alarm-based check can.
resource "aws_route53_health_check" "app" {
  count                           = local.use_shield ? 1 : 0
  type                            = "CLOUDWATCH_METRIC"
  cloudwatch_alarm_name           = aws_cloudwatch_metric_alarm.alb["slow-responses"].alarm_name
  cloudwatch_alarm_region         = var.region
  insufficient_data_health_status = "Healthy"
  tags                            = { Name = "${local.name}-app-health" }
}

# Not supported for Route 53 hosted zones, so skip those
resource "aws_shield_protection_health_check_association" "this" {
  for_each             = { for k, v in var.shield_advanced_resources : k => v if !strcontains(v, ":hostedzone/") }
  health_check_arn     = aws_route53_health_check.app[0].arn
  shield_protection_id = aws_shield_protection.this[each.key].id
}

# The Shield Response Team calls these people when a protected resource is unhealthy during an attack.
# Needs Business or Enterprise Support.
resource "aws_shield_proactive_engagement" "this" {
  count   = local.use_shield && length(var.shield_emergency_contacts) > 0 ? 1 : 0
  enabled = true

  dynamic "emergency_contact" {
    for_each = var.shield_emergency_contacts
    content {
      email_address = emergency_contact.value.email
      phone_number  = emergency_contact.value.phone
      contact_notes = emergency_contact.value.notes
    }
  }

  depends_on = [aws_shield_protection_health_check_association.this]
}

# DDoSDetected is reported in us-east-1 for CloudFront and Route 53, and in its own Region for an ALB or Elastic IP
resource "aws_cloudwatch_metric_alarm" "ddos_detected" {
  for_each            = var.shield_advanced_resources
  region              = startswith(each.value, "arn:aws:cloudfront:") || startswith(each.value, "arn:aws:route53:") ? "us-east-1" : var.region
  alarm_name          = "${local.name}-ddos-detected-${each.key}"
  alarm_description   = "Shield Advanced sees a DDoS event on ${each.key}. Open the DDoS runbook."
  namespace           = "AWS/DDoSProtection"
  metric_name         = "DDoSDetected"
  dimensions          = { ResourceArn = each.value }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  # An alarm can only notify an SNS topic in its own Region
  alarm_actions = startswith(each.value, "arn:aws:cloudfront:") || startswith(each.value, "arn:aws:route53:") ? [aws_sns_topic.ddos_alerts_global[0].arn] : [aws_sns_topic.ddos_alerts.arn]
}

resource "aws_sns_topic" "ddos_alerts_global" {
  count  = local.use_shield ? 1 : 0
  region = "us-east-1"
  name   = "${local.name}-ddos-alerts-global"
}

resource "aws_sns_topic_subscription" "email_global" {
  count     = local.use_shield && var.alert_email != "" ? 1 : 0
  region    = "us-east-1"
  topic_arn = aws_sns_topic.ddos_alerts_global[0].arn
  protocol  = "email"
  endpoint  = var.alert_email
}
