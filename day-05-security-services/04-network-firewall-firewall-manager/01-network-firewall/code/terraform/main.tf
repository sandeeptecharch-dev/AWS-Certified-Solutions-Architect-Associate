# ShopFast central inspection: AWS Network Firewall attached natively to the Transit Gateway.
#
#   spoke VPC ──► TGW [pre-inspection table: 0.0.0.0/0 → firewall] ──► Network Firewall
#                                                                          │
#   spoke / egress VPC ◄── TGW [post-inspection table: real destinations] ◄┘
#
# 💰 Each AZ costs $0.395/hour (~$288/month) + $0.065/GB, before Transit Gateway charges.

data "aws_caller_identity" "current" {}

locals {
  name = "${var.project}-${var.environment}"

  # HOME_NET = "our side". By default it is only the VPC the firewall sits in, which is wrong
  # for a central firewall: rules would silently match nothing. EXTERNAL_NET = everything else.
  home_net = sort(distinct([for s in var.spokes : s.cidr]))

  # Every VPC attachment that must send its traffic to the firewall, including the egress VPC
  # (so that replies from the internet come back through the same firewall).
  inspected_attachments = merge(
    { for k, s in var.spokes : k => s.attachment_id },
    { egress = var.egress_attachment_id },
  )
}

# ------------------------------------------------------------------ Rule groups (strict order)

# 1) Things nobody may do.
resource "aws_networkfirewall_rule_group" "baseline_deny" {
  name        = "${local.name}-baseline-deny"
  description = "Non-prod to prod or payments, outbound UDP, any internet port except TCP 443"
  type        = "STATEFUL"
  capacity    = 100 # fixed after creation: leave room to grow

  rule_group {
    rule_variables {
      ip_sets {
        key = "HOME_NET"
        ip_set {
          definition = local.home_net
        }
      }
      ip_sets {
        key = "NONPROD"
        ip_set {
          definition = var.nonprod_cidrs
        }
      }
      ip_sets {
        key = "PROTECTED"
        ip_set {
          definition = [var.prod_cidr, var.payments_cidr]
        }
      }
    }
    rules_source {
      rules_string = file("${path.module}/rules/baseline-deny.rules")
    }
    stateful_rule_options {
      rule_order = "STRICT_ORDER"
    }
  }
}

# 2) East-west traffic we do allow.
resource "aws_networkfirewall_rule_group" "east_west_allow" {
  name        = "${local.name}-east-west-allow"
  description = "Prod app subnets to the payments API"
  type        = "STATEFUL"
  capacity    = 100

  rule_group {
    rule_variables {
      ip_sets {
        key = "PAYMENTS"
        ip_set {
          definition = [var.payments_cidr]
        }
      }
      ip_sets {
        key = "PAYMENTS_CLIENTS"
        ip_set {
          definition = var.payments_client_cidrs
        }
      }
    }
    rules_source {
      rules_string = file("${path.module}/rules/east-west-allow.rules")
    }
    stateful_rule_options {
      rule_order = "STRICT_ORDER"
    }
  }
}

# 3) The egress allow list, by domain name (TLS SNI).
resource "aws_networkfirewall_rule_group" "egress_domains" {
  name        = "${local.name}-egress-domains"
  description = "HTTPS domains workloads may reach"
  type        = "STATEFUL"
  capacity    = 500

  rule_group {
    rule_variables {
      ip_sets {
        key = "HOME_NET"
        ip_set {
          definition = local.home_net
        }
      }
    }
    rules_source {
      rules_source_list {
        generated_rules_type = "ALLOWLIST"
        target_types         = ["TLS_SNI"]
        targets              = var.allowed_domains
      }
    }
    stateful_rule_options {
      rule_order = "STRICT_ORDER"
    }
  }
}

# ------------------------------------------------------------------ Firewall policy

resource "aws_networkfirewall_firewall_policy" "this" {
  name        = "${local.name}-inspection"
  description = "Default deny. Strict order: threat intel, deny, east-west allow, egress allow"

  firewall_policy {
    # The stateless engine does nothing except hand every packet to the stateful engine.
    stateless_default_actions          = ["aws:forward_to_sfe"]
    stateless_fragment_default_actions = ["aws:forward_to_sfe"]

    # No rule matched? Drop it and write an alert.
    stateful_default_actions = [
      "aws:drop_established_app_layer_to_server",
      "aws:alert_established_app_layer_to_server",
    ]

    stateful_engine_options {
      rule_order              = "STRICT_ORDER"
      stream_exception_policy = "REJECT" # after a firewall change, reset old connections so apps reconnect fast
    }

    policy_variables {
      rule_variables {
        key = "HOME_NET"
        ip_set {
          definition = local.home_net
        }
      }
    }

    dynamic "stateful_rule_group_reference" {
      for_each = var.enable_active_threat_defense ? [1] : []
      content {
        priority     = 10
        resource_arn = "arn:aws:network-firewall:${var.region}:aws-managed:stateful-rulegroup/AttackInfrastructureStrictOrder"
      }
    }
    stateful_rule_group_reference {
      priority     = 100
      resource_arn = aws_networkfirewall_rule_group.baseline_deny.arn
    }
    stateful_rule_group_reference {
      priority     = 200
      resource_arn = aws_networkfirewall_rule_group.east_west_allow.arn
    }
    stateful_rule_group_reference {
      priority     = 300
      resource_arn = aws_networkfirewall_rule_group.egress_domains.arn
    }
  }
}

# ------------------------------------------------------------------ Firewall, attached to the TGW

resource "aws_networkfirewall_firewall" "this" {
  name                = "${local.name}-inspection"
  description         = "Central inspection for all spokes"
  firewall_policy_arn = aws_networkfirewall_firewall_policy.this.arn
  transit_gateway_id  = var.transit_gateway_id

  dynamic "availability_zone_mapping" {
    for_each = var.availability_zone_ids
    content {
      availability_zone_id = availability_zone_mapping.value
    }
  }

  delete_protection                   = var.protect_from_changes
  firewall_policy_change_protection   = var.protect_from_changes
  availability_zone_change_protection = var.protect_from_changes

  # Lets you run "traffic analysis" reports: which domains did we really use in the last 30 days?
  enabled_analysis_types = ["TLS_SNI", "HTTP_HOST"]
}

locals {
  firewall_attachment_id = aws_networkfirewall_firewall.this.firewall_status[0].transit_gateway_attachment_sync_states[0].attachment_id
}

# ------------------------------------------------------------------ Transit Gateway routing

# Before inspection: everything goes to the firewall.
resource "aws_ec2_transit_gateway_route_table" "pre_inspection" {
  transit_gateway_id = var.transit_gateway_id
  tags               = { Name = "${local.name}-pre-inspection" }
}

resource "aws_ec2_transit_gateway_route" "all_to_firewall" {
  destination_cidr_block         = "0.0.0.0/0"
  transit_gateway_attachment_id  = local.firewall_attachment_id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.pre_inspection.id
}

# After inspection: go to the real destination.
resource "aws_ec2_transit_gateway_route_table" "post_inspection" {
  transit_gateway_id = var.transit_gateway_id
  tags               = { Name = "${local.name}-post-inspection" }
}

resource "aws_ec2_transit_gateway_route" "to_spoke" {
  for_each                       = var.spokes
  destination_cidr_block         = each.value.cidr
  transit_gateway_attachment_id  = each.value.attachment_id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.post_inspection.id
}

resource "aws_ec2_transit_gateway_route" "to_internet" {
  destination_cidr_block         = "0.0.0.0/0"
  transit_gateway_attachment_id  = var.egress_attachment_id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.post_inspection.id
}

resource "aws_ec2_transit_gateway_route_table_association" "firewall" {
  transit_gateway_attachment_id  = local.firewall_attachment_id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.post_inspection.id
  replace_existing_association   = true
}

# The cutover. All spokes AND the egress VPC move together: moving only some of them makes
# requests and replies take different paths, and the firewall drops half-seen connections.
resource "aws_ec2_transit_gateway_route_table_association" "inspected" {
  for_each                       = var.cutover ? local.inspected_attachments : {}
  transit_gateway_attachment_id  = each.value
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.pre_inspection.id
  replace_existing_association   = true

  depends_on = [
    aws_ec2_transit_gateway_route.all_to_firewall,
    aws_ec2_transit_gateway_route.to_spoke,
    aws_ec2_transit_gateway_route.to_internet,
    aws_ec2_transit_gateway_route_table_association.firewall,
  ]
}

# ------------------------------------------------------------------ Logs: ALERT → CloudWatch, FLOW → S3

resource "aws_cloudwatch_log_group" "alert" {
  name              = "/aws/vendedlogs/network-firewall/${local.name}-alert"
  retention_in_days = var.alert_log_retention_days
}

resource "aws_s3_bucket" "flow" {
  bucket = "${local.name}-nfw-flow-${data.aws_caller_identity.current.account_id}-${var.region}"
}

resource "aws_s3_bucket_public_access_block" "flow" {
  bucket                  = aws_s3_bucket.flow.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "flow" {
  bucket = aws_s3_bucket.flow.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "flow" {
  bucket = aws_s3_bucket.flow.id
  rule {
    id     = "archive-then-expire"
    status = "Enabled"
    filter {}

    dynamic "transition" {
      for_each = var.flow_log_retention_days > 90 ? [1] : []
      content {
        days          = 90
        storage_class = "GLACIER_IR"
      }
    }
    expiration {
      days = var.flow_log_retention_days
    }
  }
}

data "aws_iam_policy_document" "flow" {
  statement {
    sid       = "AWSLogDeliveryWrite"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.flow.arn}/*"]
    principals {
      type        = "Service"
      identifiers = ["delivery.logs.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
  statement {
    sid       = "AWSLogDeliveryAclCheck"
    actions   = ["s3:GetBucketAcl", "s3:ListBucket"]
    resources = [aws_s3_bucket.flow.arn]
    principals {
      type        = "Service"
      identifiers = ["delivery.logs.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.flow.arn, "${aws_s3_bucket.flow.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "flow" {
  bucket     = aws_s3_bucket.flow.id
  policy     = data.aws_iam_policy_document.flow.json
  depends_on = [aws_s3_bucket_public_access_block.flow]
}

resource "aws_networkfirewall_logging_configuration" "this" {
  firewall_arn = aws_networkfirewall_firewall.this.arn

  logging_configuration {
    log_destination_config {
      log_type             = "ALERT"
      log_destination_type = "CloudWatchLogs"
      log_destination = {
        logGroup = aws_cloudwatch_log_group.alert.name
      }
    }
    log_destination_config {
      log_type             = "FLOW"
      log_destination_type = "S3"
      log_destination = {
        bucketName = aws_s3_bucket.flow.id
        prefix     = "nfw-flow"
      }
    }
  }
  depends_on = [aws_s3_bucket_policy.flow]
}

# ------------------------------------------------------------------ Alarm: sudden burst of blocks

resource "aws_sns_topic" "alerts" {
  name = "${local.name}-nfw-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_cloudwatch_log_metric_filter" "blocked" {
  name           = "${local.name}-nfw-blocked"
  log_group_name = aws_cloudwatch_log_group.alert.name
  pattern        = "{ $.event.alert.action = \"blocked\" }"

  metric_transformation {
    name          = "BlockedConnections"
    namespace     = "ShopFast/NetworkFirewall"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "blocked" {
  alarm_name          = "${local.name}-nfw-blocked-burst"
  alarm_description   = "Many blocked connections: a compromised workload, or a new dependency missing from the allow list"
  namespace           = "ShopFast/NetworkFirewall"
  metric_name         = "BlockedConnections"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = var.blocked_alarm_threshold
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}
