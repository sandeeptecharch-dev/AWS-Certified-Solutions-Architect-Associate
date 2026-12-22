# ShopFast web ACL: the security officer at the main gate.
#   order: block list -> Anti-DDoS -> IP reputation -> rate limits -> known bad inputs -> SQLi -> core rules -> bots
#   default action: ALLOW (we block known-bad traffic, normal shoppers pass)
# 💰 Until 31 Jan 2027: $5/month + $1/month per rule or rule group + $0.60 per million requests
#    (this ACL with its 8 default rules: about $13/month + requests).
#    From 1 Feb 2027: $0.01/hour per protected resource + $0.60 per million requests, rules included.

data "aws_caller_identity" "current" {}

locals {
  name = "${var.project}-${var.environment}-${lower(var.scope)}"
  # Everything about a CLOUDFRONT web ACL (ACL, IP set, logs, metrics) lives in us-east-1
  waf_region = var.scope == "CLOUDFRONT" ? "us-east-1" : var.region

  # AWS managed rule groups in evaluation order. WCU = web ACL capacity units (1,500 in the basic price).
  managed_groups = {
    ip-reputation    = { priority = 20, group = "AWSManagedRulesAmazonIpReputationList", count = [] } #  25 WCU
    known-bad-inputs = { priority = 40, group = "AWSManagedRulesKnownBadInputsRuleSet", count = [] }  # 200 WCU
    sql-injection    = { priority = 50, group = "AWSManagedRulesSQLiRuleSet", count = [] }            # 200 WCU
    # 700 WCU. "Body over 8 KB" only COUNTS here; the next rule decides where big bodies are allowed.
    core-rule-set = { priority = 60, group = "AWSManagedRulesCommonRuleSet", count = ["SizeRestrictions_BODY"] }
  }
}

resource "aws_wafv2_ip_set" "blocked" {
  region             = local.waf_region
  name               = "${local.name}-blocked"
  description        = "Emergency block list. Add CIDRs here during an incident."
  scope              = var.scope
  ip_address_version = "IPV4"
  addresses          = var.blocked_cidrs
}

resource "aws_wafv2_web_acl" "edge" {
  region      = local.waf_region
  name        = local.name
  description = "ShopFast edge protection"
  scope       = var.scope

  default_action {
    allow {}
  }

  # --- 0. Emergency block list ---------------------------------------------------------------
  rule {
    name     = "block-list"
    priority = 0
    action {
      block {}
    }
    statement {
      ip_set_reference_statement {
        arn = aws_wafv2_ip_set.blocked.arn
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "block-list"
      sampled_requests_enabled   = true
    }
  }

  # --- 10. Anti-DDoS: learns normal traffic, then challenges or blocks the flood (50 WCU) -------
  dynamic "rule" {
    for_each = var.enable_anti_ddos ? [1] : []
    content {
      name     = "anti-ddos"
      priority = 10
      override_action {
        dynamic "count" {
          for_each = var.enforce ? [] : [1]
          content {}
        }
        dynamic "none" {
          for_each = var.enforce ? [1] : []
          content {}
        }
      }
      statement {
        managed_rule_group_statement {
          vendor_name = "AWS"
          name        = "AWSManagedRulesAntiDDoSRuleSet"
          managed_rule_group_configs {
            aws_managed_rules_anti_ddos_rule_set {
              sensitivity_to_block = "LOW" # block only high-suspicion requests; raise with experience
              client_side_action_config {
                challenge {
                  usage_of_action = "ENABLED"
                  sensitivity     = "HIGH"
                  # Mobile apps and API clients can't run the silent JavaScript challenge.
                  exempt_uri_regular_expression {
                    regex_string = "\\/api\\/"
                  }
                }
              }
            }
          }
        }
      }
      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = "anti-ddos"
        sampled_requests_enabled   = true
      }
    }
  }

  # --- 30/31. Rate limits. Always active, also when enforce = false ------------------------------
  rule {
    name     = "rate-limit-login"
    priority = 30
    action {
      block {
        custom_response {
          response_code = 429 # "Too Many Requests"
        }
      }
    }
    statement {
      rate_based_statement {
        limit                 = var.login_rate_limit_per_ip
        evaluation_window_sec = 300
        aggregate_key_type    = "IP"
        scope_down_statement {
          and_statement {
            statement {
              byte_match_statement {
                search_string         = var.login_path
                positional_constraint = "STARTS_WITH"
                field_to_match {
                  uri_path {}
                }
                text_transformation {
                  priority = 0
                  type     = "LOWERCASE"
                }
              }
            }
            statement {
              byte_match_statement {
                search_string         = "POST"
                positional_constraint = "EXACTLY"
                field_to_match {
                  method {}
                }
                text_transformation {
                  priority = 0
                  type     = "NONE"
                }
              }
            }
          }
        }
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-limit-login"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "rate-limit-all"
    priority = 31
    action {
      block {
        custom_response {
          response_code = 429
        }
      }
    }
    statement {
      rate_based_statement {
        limit                 = var.rate_limit_per_ip
        evaluation_window_sec = 300
        aggregate_key_type    = "IP"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-limit-all"
      sampled_requests_enabled   = true
    }
  }

  # --- 20/40/50/60. AWS managed rule groups --------------------------------------------------------
  dynamic "rule" {
    for_each = local.managed_groups
    content {
      name     = rule.key
      priority = rule.value.priority
      override_action {
        dynamic "count" {
          for_each = var.enforce ? [] : [1]
          content {}
        }
        dynamic "none" {
          for_each = var.enforce ? [1] : []
          content {}
        }
      }
      statement {
        managed_rule_group_statement {
          vendor_name = "AWS"
          name        = rule.value.group
          dynamic "rule_action_override" {
            for_each = rule.value.count
            content {
              name = rule_action_override.value
              action_to_use {
                count {}
              }
            }
          }
        }
      }
      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = rule.key
        sampled_requests_enabled   = true
      }
    }
  }

  # --- 61. Big bodies: fine for customer photos, suspicious everywhere else ------------------------
  rule {
    name     = "big-body-outside-uploads"
    priority = 61
    action {
      dynamic "count" {
        for_each = var.enforce ? [] : [1]
        content {}
      }
      dynamic "block" {
        for_each = var.enforce ? [1] : []
        content {}
      }
    }
    statement {
      and_statement {
        statement {
          label_match_statement {
            scope = "LABEL"
            key   = "awswaf:managed:aws:core-rule-set:SizeRestrictions_Body"
          }
        }
        statement {
          not_statement {
            statement {
              byte_match_statement {
                search_string         = var.upload_path
                positional_constraint = "STARTS_WITH"
                field_to_match {
                  uri_path {}
                }
                text_transformation {
                  priority = 0
                  type     = "NONE"
                }
              }
            }
          }
        }
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "big-body-outside-uploads"
      sampled_requests_enabled   = true
    }
  }

  # --- 70. Bot Control, last and scoped down: pay only for the pages scrapers love (50 WCU) ---------
  dynamic "rule" {
    for_each = var.enable_bot_control ? [1] : []
    content {
      name     = "bot-control"
      priority = 70
      override_action {
        dynamic "count" {
          for_each = var.enforce ? [] : [1]
          content {}
        }
        dynamic "none" {
          for_each = var.enforce ? [1] : []
          content {}
        }
      }
      statement {
        managed_rule_group_statement {
          vendor_name = "AWS"
          name        = "AWSManagedRulesBotControlRuleSet"
          managed_rule_group_configs {
            aws_managed_rules_bot_control_rule_set {
              inspection_level = "COMMON" # TARGETED is a paid premium protection
            }
          }
          scope_down_statement {
            byte_match_statement {
              search_string         = "/search"
              positional_constraint = "STARTS_WITH"
              field_to_match {
                uri_path {}
              }
              text_transformation {
                priority = 0
                type     = "NONE"
              }
            }
          }
        }
      }
      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = "bot-control"
        sampled_requests_enabled   = true
      }
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = local.name
    sampled_requests_enabled   = true
  }

  tags = { Name = local.name }
}

# CloudFront is attached the other way round: web_acl_id = this ACL's ARN on the distribution.
resource "aws_wafv2_web_acl_association" "regional" {
  for_each     = var.resource_arns
  region       = local.waf_region
  resource_arn = each.value
  web_acl_arn  = aws_wafv2_web_acl.edge.arn
}

# ---------------------------------------------------------------------------
# Logs: blocked, counted and challenged requests only (normal shoppers are dropped = cheaper)
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "waf" {
  region            = local.waf_region
  name              = "aws-waf-logs-${local.name}" # the aws-waf-logs- prefix is mandatory
  retention_in_days = var.log_retention_days
}

data "aws_iam_policy_document" "waf_logs" {
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.waf.arn}:*"]
    principals {
      type        = "Service"
      identifiers = ["delivery.logs.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:logs:${local.waf_region}:${data.aws_caller_identity.current.account_id}:*"]
    }
  }
}

resource "aws_cloudwatch_log_resource_policy" "waf" {
  region          = local.waf_region
  policy_name     = "aws-waf-logs-${local.name}"
  policy_document = data.aws_iam_policy_document.waf_logs.json
}

resource "aws_wafv2_web_acl_logging_configuration" "edge" {
  region                  = local.waf_region
  resource_arn            = aws_wafv2_web_acl.edge.arn
  log_destination_configs = [aws_cloudwatch_log_group.waf.arn]

  # Never store session tokens in logs
  redacted_fields {
    single_header {
      name = "authorization"
    }
  }
  redacted_fields {
    single_header {
      name = "cookie"
    }
  }

  logging_filter {
    default_behavior = "DROP"
    filter {
      behavior    = "KEEP"
      requirement = "MEETS_ANY"
      dynamic "condition" {
        for_each = ["BLOCK", "COUNT", "CAPTCHA", "CHALLENGE", "EXCLUDED_AS_COUNT"]
        content {
          action_condition {
            action = condition.value
          }
        }
      }
    }
  }

  depends_on = [aws_cloudwatch_log_resource_policy.waf]
}

# ---------------------------------------------------------------------------
# Alarm: a jump in blocked requests (attack, or a bad rule blocking real customers)
# ---------------------------------------------------------------------------
resource "aws_sns_topic" "waf_alerts" {
  region = local.waf_region
  name   = "${local.name}-waf-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  region    = local.waf_region
  topic_arn = aws_sns_topic.waf_alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_cloudwatch_metric_alarm" "blocked" {
  region              = local.waf_region
  alarm_name          = "${local.name}-blocked-requests"
  alarm_description   = "Many blocked requests. Attack or false positive? Check top rules and clients in the WAF logs."
  namespace           = "AWS/WAFV2"
  metric_name         = "BlockedRequests"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = var.blocked_requests_alarm
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.waf_alerts.arn]

  # CloudFront metrics have no Region dimension
  dimensions = merge(
    { WebACL = local.name, Rule = "ALL" },
    var.scope == "REGIONAL" ? { Region = var.region } : {}
  )
}
