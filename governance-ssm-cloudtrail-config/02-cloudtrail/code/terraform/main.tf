# ShopFast audit trail: "who did what, when, from where" for every account action.
#   - Multi-Region trail, global service events (IAM, STS, CloudFront), log file validation
#   - S3 bucket: KMS-encrypted, versioned, TLS-only, lifecycle to Glacier IR, optional Object Lock
#   - CloudWatch Logs copy + metric filters + alarms (root use, trail tampering, SG changes, ...)
#   - EventBridge rule: anyone touching the trail -> SNS within seconds
# 💰 First copy of management events: free. S3 storage (cents), KMS $1/month, CloudWatch Logs
#    ingestion ($0.67/GB in Mumbai), alarms $0.10 each/month. Data events and Insights only if enabled.

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  account_id  = data.aws_caller_identity.current.account_id
  partition   = data.aws_partition.current.partition
  name        = "${var.project}-${var.environment}"
  bucket_name = "${var.project}-cloudtrail-${local.account_id}-${var.region}"
  # The trail ARN is known before the trail exists, so policies can name it (confused-deputy protection).
  trail_arn = "arn:${local.partition}:cloudtrail:${var.region}:${local.account_id}:trail/${var.trail_name}"
  log_prefixes = compact([
    "${local.bucket_name}/AWSLogs/${local.account_id}/*",
    var.is_organization_trail ? "${local.bucket_name}/AWSLogs/${var.organization_id}/*" : "",
  ])
}

# ---------------------------------------------------------------------------
# KMS key for log files (CloudTrail may only encrypt for THIS trail; account may decrypt)
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "trail_key" {
  statement {
    sid       = "EnableIAMPolicies"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:${local.partition}:iam::${local.account_id}:root"]
    }
  }

  statement {
    sid       = "CloudTrailEncryptLogs"
    actions   = ["kms:GenerateDataKey*"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
    condition {
      test     = "StringLike"
      variable = "kms:EncryptionContext:aws:cloudtrail:arn"
      values   = ["arn:${local.partition}:cloudtrail:*:${local.account_id}:trail/*"]
    }
  }

  statement {
    sid       = "CloudTrailDescribeKey"
    actions   = ["kms:DescribeKey"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
  }

  # Investigators in this account can read logs (still need IAM permission + s3:GetObject).
  statement {
    sid       = "AccountDecryptLogs"
    actions   = ["kms:Decrypt", "kms:ReEncryptFrom"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["*"]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:CallerAccount"
      values   = [local.account_id]
    }
    condition {
      test     = "StringLike"
      variable = "kms:EncryptionContext:aws:cloudtrail:arn"
      values   = ["arn:${local.partition}:cloudtrail:*:${local.account_id}:trail/*"]
    }
  }
}

resource "aws_kms_key" "trail" {
  count                   = var.create_kms_key ? 1 : 0
  description             = "ShopFast CloudTrail log files"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.trail_key.json
  tags                    = { Name = "${local.name}-cloudtrail" }
}

resource "aws_kms_alias" "trail" {
  count         = var.create_kms_key ? 1 : 0
  name          = "alias/${local.name}-cloudtrail"
  target_key_id = aws_kms_key.trail[0].key_id
}

# ---------------------------------------------------------------------------
# S3 bucket for log files
# ---------------------------------------------------------------------------
resource "aws_s3_bucket" "trail" {
  bucket              = local.bucket_name
  object_lock_enabled = var.enable_object_lock
  force_destroy       = var.environment == "lab" # prod logs must never be destroyable by Terraform
  tags                = { Name = local.bucket_name, DataClass = "audit" }
}

resource "aws_s3_bucket_ownership_controls" "trail" {
  bucket = aws_s3_bucket.trail.id
  rule {
    object_ownership = "BucketOwnerEnforced" # ACLs off; the bucket owner owns every log file
  }
}

resource "aws_s3_bucket_public_access_block" "trail" {
  bucket                  = aws_s3_bucket.trail.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "trail" {
  bucket = aws_s3_bucket.trail.id
  versioning_configuration {
    status = "Enabled" # an overwritten or deleted log file can be recovered
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "trail" {
  bucket = aws_s3_bucket.trail.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = var.create_kms_key ? "aws:kms" : "AES256"
      kms_master_key_id = var.create_kms_key ? aws_kms_key.trail[0].arn : null
    }
    bucket_key_enabled = var.create_kms_key
  }
}

resource "aws_s3_bucket_object_lock_configuration" "trail" {
  count  = var.enable_object_lock ? 1 : 0
  bucket = aws_s3_bucket.trail.id
  rule {
    default_retention {
      mode = "GOVERNANCE" # COMPLIANCE = not even root can shorten it; start with GOVERNANCE
      days = var.object_lock_days
    }
  }
  depends_on = [aws_s3_bucket_versioning.trail]
}

resource "aws_s3_bucket_lifecycle_configuration" "trail" {
  bucket = aws_s3_bucket.trail.id

  rule {
    id     = "audit-log-retention"
    status = "Enabled"
    filter {
      prefix = "AWSLogs/"
    }
    transition {
      days          = var.glacier_after_days
      storage_class = "GLACIER_IR" # rarely read, but readable in milliseconds during an investigation
    }
    expiration {
      days = var.log_retention_days
    }
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }

  depends_on = [aws_s3_bucket_versioning.trail]
}

data "aws_iam_policy_document" "trail_bucket" {
  statement {
    sid       = "AWSCloudTrailAclCheck"
    actions   = ["s3:GetBucketAcl"]
    resources = [aws_s3_bucket.trail.arn]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  statement {
    sid       = "AWSCloudTrailWrite"
    actions   = ["s3:PutObject"]
    resources = [for p in local.log_prefixes : "arn:${local.partition}:s3:::${p}"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.trail.arn, "${aws_s3_bucket.trail.arn}/*"]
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

  # Outside labs, nobody deletes audit logs by hand (not even admins).
  # Lifecycle expiration is done by S3 itself and is not blocked by this statement.
  dynamic "statement" {
    for_each = var.environment == "lab" ? [] : [1]
    content {
      sid       = "DenyLogDeletion"
      effect    = "Deny"
      actions   = ["s3:DeleteObject", "s3:DeleteObjectVersion"]
      resources = ["${aws_s3_bucket.trail.arn}/AWSLogs/*"]
      principals {
        type        = "*"
        identifiers = ["*"]
      }
    }
  }
}

resource "aws_s3_bucket_policy" "trail" {
  bucket     = aws_s3_bucket.trail.id
  policy     = data.aws_iam_policy_document.trail_bucket.json
  depends_on = [aws_s3_bucket_public_access_block.trail]
}

# ---------------------------------------------------------------------------
# CloudWatch Logs copy (searchable, drives metric filters and alarms)
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "trail" {
  name              = "/aws/cloudtrail/${var.trail_name}"
  retention_in_days = var.cloudwatch_retention_days
}

data "aws_iam_policy_document" "cloudtrail_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }
}

resource "aws_iam_role" "trail_to_cwl" {
  name               = "${local.name}-cloudtrail-to-cwl"
  assume_role_policy = data.aws_iam_policy_document.cloudtrail_trust.json
}

resource "aws_iam_role_policy" "trail_to_cwl" {
  name = "write-trail-log-group"
  role = aws_iam_role.trail_to_cwl.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource = "${aws_cloudwatch_log_group.trail.arn}:log-stream:*"
    }]
  })
}

# ---------------------------------------------------------------------------
# The trail
# ---------------------------------------------------------------------------
resource "aws_cloudtrail" "audit" {
  name                          = var.trail_name
  s3_bucket_name                = aws_s3_bucket.trail.id
  is_multi_region_trail         = true # an attacker's favourite trick is a Region nobody watches
  include_global_service_events = true # IAM, STS, CloudFront events
  enable_log_file_validation    = true # hourly signed digest files: proves logs were not edited
  is_organization_trail         = var.is_organization_trail
  kms_key_id                    = var.create_kms_key ? aws_kms_key.trail[0].arn : null
  cloud_watch_logs_group_arn    = "${aws_cloudwatch_log_group.trail.arn}:*"
  cloud_watch_logs_role_arn     = aws_iam_role.trail_to_cwl.arn

  # Advanced event selectors: management events always, data events only where we ask.
  advanced_event_selector {
    name = "All management events"
    field_selector {
      field  = "eventCategory"
      equals = ["Management"]
    }
  }

  dynamic "advanced_event_selector" {
    for_each = length(var.data_event_bucket_arns) > 0 ? [1] : []
    content {
      name = "S3 object writes and deletes on sensitive buckets"
      field_selector {
        field  = "eventCategory"
        equals = ["Data"]
      }
      field_selector {
        field  = "resources.type"
        equals = ["AWS::S3::Object"]
      }
      field_selector {
        field  = "readOnly"
        equals = ["false"] # writes only: GETs on a busy bucket would cost far more
      }
      field_selector {
        field       = "resources.ARN"
        starts_with = [for b in var.data_event_bucket_arns : "${b}/"]
      }
    }
  }

  dynamic "insight_selector" {
    for_each = var.enable_insights ? ["ApiCallRateInsight", "ApiErrorRateInsight"] : []
    content {
      insight_type = insight_selector.value
    }
  }

  depends_on = [aws_s3_bucket_policy.trail, aws_iam_role_policy.trail_to_cwl]
}

# ---------------------------------------------------------------------------
# Alerts: SNS topic, metric filters + alarms, EventBridge for trail tampering
# ---------------------------------------------------------------------------
# Not encrypted with aws/sns on purpose: CloudWatch alarms and EventBridge can't use that key.
# Use a CMK that allows cloudwatch.amazonaws.com and events.amazonaws.com if your policy requires it.
resource "aws_sns_topic" "security_alerts" {
  name = "${local.name}-security-alerts"
}

data "aws_iam_policy_document" "security_alerts" {
  statement {
    sid       = "AllowCloudWatchAndEventBridge"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.security_alerts.arn]
    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com", "events.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "security_alerts" {
  arn    = aws_sns_topic.security_alerts.arn
  policy = data.aws_iam_policy_document.security_alerts.json
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.security_alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

locals {
  # CIS AWS Foundations-style filters. Each becomes a metric + an alarm at >= 1 in 5 minutes.
  metric_filters = {
    RootAccountUsage      = "{ $.userIdentity.type = \"Root\" && $.userIdentity.invokedBy NOT EXISTS && $.eventType != \"AwsServiceEvent\" }"
    TrailTampering        = "{ ($.eventName = StopLogging) || ($.eventName = DeleteTrail) || ($.eventName = UpdateTrail) || ($.eventName = PutEventSelectors) }"
    SecurityGroupChanges  = "{ ($.eventName = AuthorizeSecurityGroupIngress) || ($.eventName = RevokeSecurityGroupIngress) || ($.eventName = CreateSecurityGroup) || ($.eventName = DeleteSecurityGroup) }"
    ConsoleLoginNoMFA     = "{ ($.eventName = ConsoleLogin) && ($.additionalEventData.MFAUsed != \"Yes\") && ($.userIdentity.type = \"IAMUser\") && ($.responseElements.ConsoleLogin = \"Success\") }"
    UnauthorizedApiCalls  = "{ ($.errorCode = \"*UnauthorizedOperation\") || ($.errorCode = \"AccessDenied*\") }"
    ConfigRecorderChanges = "{ ($.eventSource = config.amazonaws.com) && (($.eventName = StopConfigurationRecorder) || ($.eventName = DeleteDeliveryChannel) || ($.eventName = DeleteConfigurationRecorder)) }"
  }
  # Unauthorized calls happen a little all the time (tools probing permissions): alarm only on a burst.
  alarm_thresholds = { UnauthorizedApiCalls = 20 }
}

resource "aws_cloudwatch_log_metric_filter" "security" {
  for_each       = local.metric_filters
  name           = each.key
  log_group_name = aws_cloudwatch_log_group.trail.name
  pattern        = each.value

  metric_transformation {
    name          = each.key
    namespace     = "ShopFast/CloudTrail"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "security" {
  for_each            = local.metric_filters
  alarm_name          = "${local.name}-${each.key}"
  alarm_description   = "CloudTrail metric filter ${each.key} matched. Investigate in CloudTrail event history."
  namespace           = "ShopFast/CloudTrail"
  metric_name         = each.key
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = lookup(local.alarm_thresholds, each.key, 1)
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.security_alerts.arn]

  depends_on = [aws_cloudwatch_log_metric_filter.security]
}

# EventBridge is faster than the CloudWatch Logs path (seconds, not minutes).
resource "aws_cloudwatch_event_rule" "trail_tampering" {
  name        = "${local.name}-cloudtrail-tampering"
  description = "Someone stopped, deleted or changed a CloudTrail trail"
  event_pattern = jsonencode({
    source        = ["aws.cloudtrail"]
    "detail-type" = ["AWS API Call via CloudTrail"]
    detail = {
      eventSource = ["cloudtrail.amazonaws.com"]
      eventName   = ["StopLogging", "DeleteTrail", "UpdateTrail", "PutEventSelectors"]
    }
  })
}

resource "aws_cloudwatch_event_target" "trail_tampering" {
  rule      = aws_cloudwatch_event_rule.trail_tampering.name
  target_id = "sns"
  arn       = aws_sns_topic.security_alerts.arn
}
