# ShopFast TLS: DNS-validated ACM certificates, ALB HTTPS listener and an expiry alarm.
# Free: ACM public certificates and ALB listeners cost nothing (the ALB itself is billed separately).
# Small cost: Route 53 records (included in the hosted zone fee), CloudWatch alarm ($0.10/month).

locals {
  name = "${var.project}-${var.environment}"
}

# ---------------------------------------------------------------------------
# 1. Regional certificate (for the ALB in var.region)
# ---------------------------------------------------------------------------
resource "aws_acm_certificate" "regional" {
  domain_name               = var.domain_name
  subject_alternative_names = var.subject_alternative_names
  validation_method         = "DNS" # renews automatically while the CNAME stays in DNS
  key_algorithm             = var.key_algorithm

  options {
    certificate_transparency_logging_preference = "ENABLED" # browsers require CT logging
  }

  tags = {
    Name = "${local.name}-api-cert"
  }

  lifecycle {
    create_before_destroy = true # a replacement cert is attached before the old one is removed
  }
}

# A wildcard and its base name share one validation record, so group by record name.
resource "aws_route53_record" "regional_validation" {
  for_each = {
    for o in aws_acm_certificate.regional.domain_validation_options : o.resource_record_name => o...
  }

  zone_id         = var.hosted_zone_id
  name            = each.key
  type            = each.value[0].resource_record_type
  records         = [each.value[0].resource_record_value]
  ttl             = 300
  allow_overwrite = true # safe: the record content is deterministic per domain
}

# Waits (up to the timeout) until ACM says ISSUED.
resource "aws_acm_certificate_validation" "regional" {
  certificate_arn         = aws_acm_certificate.regional.arn
  validation_record_fqdns = [for r in aws_route53_record.regional_validation : r.fqdn]

  timeouts {
    create = "45m"
  }
}

# ---------------------------------------------------------------------------
# 2. Optional CloudFront certificate (must live in us-east-1)
# ---------------------------------------------------------------------------
resource "aws_acm_certificate" "cloudfront" {
  count    = var.create_cloudfront_certificate ? 1 : 0
  provider = aws.us_east_1

  domain_name               = var.cloudfront_domain_names[0]
  subject_alternative_names = slice(var.cloudfront_domain_names, 1, length(var.cloudfront_domain_names))
  validation_method         = "DNS"
  key_algorithm             = var.key_algorithm

  tags = {
    Name = "${local.name}-cloudfront-cert"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "cloudfront_validation" {
  for_each = var.create_cloudfront_certificate ? {
    for o in aws_acm_certificate.cloudfront[0].domain_validation_options : o.resource_record_name => o...
  } : {}

  zone_id         = var.hosted_zone_id
  name            = each.key
  type            = each.value[0].resource_record_type
  records         = [each.value[0].resource_record_value]
  ttl             = 300
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "cloudfront" {
  count    = var.create_cloudfront_certificate ? 1 : 0
  provider = aws.us_east_1

  certificate_arn         = aws_acm_certificate.cloudfront[0].arn
  validation_record_fqdns = [for r in aws_route53_record.cloudfront_validation : r.fqdn]
}

# ---------------------------------------------------------------------------
# 3. Optional ALB listeners: HTTPS 443 with a modern TLS policy, HTTP 80 redirects
# ---------------------------------------------------------------------------
locals {
  create_listeners = var.alb_arn != null && var.target_group_arn != null
}

resource "aws_lb_listener" "https" {
  count = local.create_listeners ? 1 : 0

  load_balancer_arn = var.alb_arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = var.ssl_policy
  certificate_arn   = aws_acm_certificate_validation.regional.certificate_arn # waits for ISSUED

  default_action {
    type             = "forward"
    target_group_arn = var.target_group_arn
  }

  tags = {
    Name = "${local.name}-https"
  }
}

resource "aws_lb_listener" "http_redirect" {
  count = local.create_listeners ? 1 : 0

  load_balancer_arn = var.alb_arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }

  tags = {
    Name = "${local.name}-http-redirect"
  }
}

# ---------------------------------------------------------------------------
# 4. Expiry alarm: an ACM-issued cert should never get below 45 days.
#    If it does, renewal is broken (CNAME deleted, cert not in use, CAA record).
# ---------------------------------------------------------------------------
resource "aws_sns_topic" "cert_alerts" {
  name              = "${local.name}-cert-alerts"
  kms_master_key_id = "alias/aws/sns" # encrypted topic
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alarm_email == null ? 0 : 1
  topic_arn = aws_sns_topic.cert_alerts.arn
  protocol  = "email"
  endpoint  = var.alarm_email
}

resource "aws_cloudwatch_metric_alarm" "days_to_expiry" {
  alarm_name          = "${local.name}-api-cert-days-to-expiry"
  alarm_description   = "ACM certificate ${var.domain_name} expires in < ${var.alarm_days_to_expiry} days. Check renewal status."
  namespace           = "AWS/CertificateManager"
  metric_name         = "DaysToExpiry"
  dimensions          = { CertificateArn = aws_acm_certificate.regional.arn }
  statistic           = "Minimum"
  period              = 86400 # ACM publishes the metric once a day
  evaluation_periods  = 1
  comparison_operator = "LessThanThreshold"
  threshold           = var.alarm_days_to_expiry
  treat_missing_data  = "breaching" # no data for 2 days = something is wrong
  alarm_actions       = [aws_sns_topic.cert_alerts.arn]
  ok_actions          = [aws_sns_topic.cert_alerts.arn]
}

# EventBridge: ACM's own "approaching expiration" event for ANY certificate in the Region.
resource "aws_cloudwatch_event_rule" "acm_expiry" {
  name        = "${local.name}-acm-approaching-expiration"
  description = "Any ACM certificate in this Region is close to expiry or needs action"
  event_pattern = jsonencode({
    source      = ["aws.acm"]
    detail-type = ["ACM Certificate Approaching Expiration", "ACM Certificate Renewal Action Required"]
  })
}

resource "aws_cloudwatch_event_target" "acm_expiry_sns" {
  rule = aws_cloudwatch_event_rule.acm_expiry.name
  arn  = aws_sns_topic.cert_alerts.arn
}

# Allow EventBridge (and CloudWatch alarms) to publish to the topic, nothing else.
data "aws_iam_policy_document" "topic" {
  statement {
    sid       = "AllowEventBridgeAndCloudWatch"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.cert_alerts.arn]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com", "cloudwatch.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

data "aws_caller_identity" "current" {}

resource "aws_sns_topic_policy" "cert_alerts" {
  arn    = aws_sns_topic.cert_alerts.arn
  policy = data.aws_iam_policy_document.topic.json
}
