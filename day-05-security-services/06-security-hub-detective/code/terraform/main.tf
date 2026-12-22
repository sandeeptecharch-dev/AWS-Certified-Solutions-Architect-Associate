# ShopFast findings hub: Security Hub CSPM + alert routing + Detective behavior graph.
#
#   GuardDuty, Inspector, Config, CSPM checks ─► Security Hub CSPM ─► automation rules
#        ─► EventBridge ─► SNS (on-call)            Detective graph ─► investigations
#
# AWS Config must already be recording (see 11.2, 03-aws-config), or controls have nothing to check.

data "aws_partition" "current" {}

locals {
  name      = "${var.project}-${var.environment}"
  partition = data.aws_partition.current.partition
}

# ---------------------------------------------------------------------------
# 1. Security Hub CSPM: checks + one place for findings
# ---------------------------------------------------------------------------
resource "aws_securityhub_account" "this" {
  enable_default_standards  = false              # we choose standards ourselves (the default set includes old CIS 1.2.0)
  control_finding_generator = "SECURITY_CONTROL" # one finding per control, even if 3 standards use it
  auto_enable_controls      = true               # new controls in our standards turn on by themselves
}

resource "aws_securityhub_standards_subscription" "this" {
  for_each      = var.standards
  standards_arn = "arn:${local.partition}:securityhub:${var.region}::standards/${each.value}"
  depends_on    = [aws_securityhub_account.this]
}

# Copy findings from other Regions into this home Region.
resource "aws_securityhub_finding_aggregator" "this" {
  count             = length(var.aggregate_regions) > 0 ? 1 : 0
  linking_mode      = "SPECIFIED_REGIONS"
  specified_regions = var.aggregate_regions
  depends_on        = [aws_securityhub_account.this]
}

# ---------------------------------------------------------------------------
# 2. Automation rules: decide once, apply to every new finding
# ---------------------------------------------------------------------------
# Rule 1: HIGH on a business-critical app becomes CRITICAL.
resource "aws_securityhub_automation_rule" "raise_critical_apps" {
  rule_name   = "${local.name}-raise-critical-apps"
  description = "HIGH findings on payments or orders-api are treated as CRITICAL"
  rule_order  = 1

  criteria {
    severity_label {
      comparison = "EQUALS"
      value      = "HIGH"
    }
    record_state {
      comparison = "EQUALS"
      value      = "ACTIVE"
    }
    dynamic "resource_tags" {
      for_each = var.critical_apps
      content {
        comparison = "EQUALS"
        key        = "App"
        value      = resource_tags.value
      }
    }
  }

  actions {
    type = "FINDING_FIELDS_UPDATE"
    finding_fields_update {
      criticality = 90
      severity {
        label = "CRITICAL"
      }
      note {
        text       = "Raised to CRITICAL: business-critical app"
        updated_by = "terraform-automation-rule"
      }
    }
  }

  depends_on = [aws_securityhub_account.this]
}

# Rule 2: LOW and INFORMATIONAL noise from dev is suppressed (still searchable, never paged).
resource "aws_securityhub_automation_rule" "suppress_dev_noise" {
  rule_name   = "${local.name}-suppress-dev-noise"
  description = "LOW and INFORMATIONAL findings on Environment=dev resources"
  rule_order  = 10

  criteria {
    severity_label {
      comparison = "EQUALS"
      value      = "LOW"
    }
    severity_label {
      comparison = "EQUALS"
      value      = "INFORMATIONAL"
    }
    resource_tags {
      comparison = "EQUALS"
      key        = "Environment"
      value      = "dev"
    }
  }

  actions {
    type = "FINDING_FIELDS_UPDATE"
    finding_fields_update {
      workflow {
        status = "SUPPRESSED"
      }
      note {
        text       = "Accepted risk: low severity in dev"
        updated_by = "terraform-automation-rule"
      }
    }
  }

  depends_on = [aws_securityhub_account.this]
}

# ---------------------------------------------------------------------------
# 3. Insight: which resource has the most open urgent findings?
# ---------------------------------------------------------------------------
resource "aws_securityhub_insight" "worst_resources" {
  name               = "${local.name}: resources with the most open urgent findings"
  group_by_attribute = "ResourceId"

  filters {
    severity_label {
      comparison = "EQUALS"
      value      = "CRITICAL"
    }
    severity_label {
      comparison = "EQUALS"
      value      = "HIGH"
    }
    workflow_status {
      comparison = "EQUALS"
      value      = "NEW"
    }
    record_state {
      comparison = "EQUALS"
      value      = "ACTIVE"
    }
  }

  depends_on = [aws_securityhub_account.this]
}

# ---------------------------------------------------------------------------
# 4. Alerts: urgent findings (automatic) and a "send to on-call" button (manual)
# ---------------------------------------------------------------------------
resource "aws_securityhub_action_target" "investigate" {
  name        = "Investigate"
  identifier  = "Investigate"
  description = "Send the selected finding to the security on-call for a Detective investigation"
  depends_on  = [aws_securityhub_account.this]
}

resource "aws_sns_topic" "findings" {
  name = "${local.name}-security-findings"
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.findings.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

data "aws_iam_policy_document" "topic" {
  statement {
    sid       = "AllowOurEventBridgeRules"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.findings.arn]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values = [
        aws_cloudwatch_event_rule.urgent.arn,
        aws_cloudwatch_event_rule.investigate.arn,
      ]
    }
  }
}

resource "aws_sns_topic_policy" "findings" {
  arn    = aws_sns_topic.findings.arn
  policy = data.aws_iam_policy_document.topic.json
}

# Fires for each create AND update of a matching finding. Workflow.Status = NEW keeps
# repeats down: set the finding to NOTIFIED once someone owns it.
resource "aws_cloudwatch_event_rule" "urgent" {
  name        = "${local.name}-securityhub-urgent"
  description = "New CRITICAL findings from Security Hub CSPM"
  event_pattern = jsonencode({
    source      = ["aws.securityhub"]
    detail-type = ["Security Hub Findings - Imported"]
    detail = {
      findings = {
        Severity    = { Label = ["CRITICAL"] }
        Workflow    = { Status = ["NEW"] }
        RecordState = ["ACTIVE"]
      }
    }
  })
}

resource "aws_cloudwatch_event_rule" "investigate" {
  name        = "${local.name}-securityhub-investigate"
  description = "Someone chose Actions > Investigate on a finding"
  event_pattern = jsonencode({
    source      = ["aws.securityhub"]
    detail-type = ["Security Hub Findings - Custom Action"]
    resources   = [aws_securityhub_action_target.investigate.arn]
  })
}

resource "aws_cloudwatch_event_target" "sns" {
  for_each = {
    urgent      = aws_cloudwatch_event_rule.urgent.name
    investigate = aws_cloudwatch_event_rule.investigate.name
  }
  rule = each.value
  arn  = aws_sns_topic.findings.arn

  input_transformer {
    input_paths = {
      severity = "$.detail.findings[0].Severity.Label"
      title    = "$.detail.findings[0].Title"
      resource = "$.detail.findings[0].Resources[0].Id"
      account  = "$.detail.findings[0].AwsAccountId"
      region   = "$.region"
    }
    input_template = "\"[<severity>] <title> | resource: <resource> | account: <account> | region: <region>\""
  }
}

# ---------------------------------------------------------------------------
# 5. Detective: the investigation graph (💰 per GB after the 30-day trial)
# ---------------------------------------------------------------------------
# One graph per account per Region. Destroying it deletes up to a year of history for good.
resource "aws_detective_graph" "this" {
  count = var.enable_detective ? 1 : 0
  tags  = { Name = "${local.name}-graph" }
}

# ---------------------------------------------------------------------------
# 6. Security Hub Essentials (💰 paid plan, optional)
# ---------------------------------------------------------------------------
# Provider 6.75.0 has no "plan" argument on this resource, and the API default is the PAID
# Essentials plan. For the free core plan use the CLI:
#   aws securityhub enable-security-hub-v2 --security-hub-plan SECURITYHUB
resource "aws_securityhub_account_v2" "essentials" {
  count = var.enable_essentials ? 1 : 0
  tags  = { Name = "${local.name}-security-hub" }
}
