# ShopFast Amazon Inspector: turn scanning on, choose which images are re-scanned,
# hide accepted risks, and send only the urgent findings to the on-call engineer.

data "aws_caller_identity" "current" {}

# ---------- 1. Turn Inspector on ----------
resource "aws_inspector2_enabler" "this" {
  account_ids    = [data.aws_caller_identity.current.account_id]
  resource_types = var.scan_types

  # Set the ECR rules first, so Inspector does not start on every repository.
  depends_on = [aws_ecr_registry_scanning_configuration.this]
}

# ---------- 2. ECR: continuous for prod, on push for the rest ----------
resource "aws_ecr_registry_scanning_configuration" "this" {
  count     = var.manage_ecr_scanning && contains(var.scan_types, "ECR") ? 1 : 0
  scan_type = "ENHANCED"

  dynamic "rule" {
    for_each = length(var.continuous_repositories) > 0 ? [1] : []
    content {
      scan_frequency = "CONTINUOUS_SCAN"
      dynamic "repository_filter" {
        for_each = var.continuous_repositories
        content {
          filter      = repository_filter.value
          filter_type = "WILDCARD"
        }
      }
    }
  }

  dynamic "rule" {
    for_each = length(var.on_push_repositories) > 0 ? [1] : []
    content {
      scan_frequency = "SCAN_ON_PUSH"
      dynamic "repository_filter" {
        for_each = var.on_push_repositories
        content {
          filter      = repository_filter.value
          filter_type = "WILDCARD"
        }
      }
    }
  }
}

# ---------- 3. Suppression rules for accepted risks ----------
# The finding still exists (status SUPPRESSED); it just leaves the active list.
resource "aws_inspector2_filter" "accepted" {
  for_each    = var.accepted_vulnerabilities
  name        = "accepted-${lower(each.key)}"
  action      = "SUPPRESS"
  description = each.value
  reason      = each.value

  filter_criteria {
    vulnerability_id {
      comparison = "EQUALS"
      value      = each.key
    }
  }

  depends_on = [aws_inspector2_enabler.this]
}

# ---------- 4. Alert: critical AND a known exploit AND a fix exists ----------
resource "aws_sns_topic" "alerts" {
  name              = "${var.project}-inspector-alerts"
  kms_master_key_id = aws_kms_key.alerts.id
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# EventBridge cannot publish to a topic encrypted with the AWS managed key (alias/aws/sns),
# so the topic uses a customer managed key ($1/month).
resource "aws_kms_key" "alerts" {
  description             = "Encrypts Inspector alert messages"
  enable_key_rotation     = true
  deletion_window_in_days = 7
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountAdministration"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "EventBridgePublishesToEncryptedTopic"
        Effect    = "Allow"
        Principal = { Service = "events.amazonaws.com" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey*"]
        Resource  = "*"
        Condition = { StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id } }
      }
    ]
  })
}

resource "aws_sns_topic_policy" "alerts" {
  arn = aws_sns_topic.alerts.arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowOnlyThisRule"
      Effect    = "Allow"
      Principal = { Service = "events.amazonaws.com" }
      Action    = "sns:Publish"
      Resource  = aws_sns_topic.alerts.arn
      Condition = { ArnEquals = { "aws:SourceArn" = aws_cloudwatch_event_rule.urgent.arn } }
    }]
  })
}

resource "aws_cloudwatch_event_rule" "urgent" {
  name        = "${var.project}-inspector-urgent"
  description = "Active critical Inspector findings that have a known exploit and a fix"
  event_pattern = jsonencode({
    source        = ["aws.inspector2"]
    "detail-type" = ["Inspector2 Finding"]
    detail = {
      status           = ["ACTIVE"]
      severity         = ["CRITICAL"]
      exploitAvailable = ["YES"]
      fixAvailable     = ["YES", "PARTIAL"]
    }
  })
}

resource "aws_cloudwatch_event_target" "sns" {
  rule = aws_cloudwatch_event_rule.urgent.name
  arn  = aws_sns_topic.alerts.arn

  input_transformer {
    input_paths = {
      title    = "$.detail.title"
      severity = "$.detail.severity"
      resource = "$.detail.resources[0].id"
      type     = "$.detail.resources[0].type"
      seen     = "$.detail.firstObservedAt"
    }
    input_template = "\"Inspector <severity>: <title>. Resource: <type> <resource>. First seen: <seen>. An exploit is known and a fix exists: patch or rebuild within 48 hours.\""
  }
}
