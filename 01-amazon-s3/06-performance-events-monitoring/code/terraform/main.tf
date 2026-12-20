# ShopFast image pipeline plumbing:
#   bucket ─ObjectCreated(images/uploads/*.jpg)→ SQS image-resize (+DLQ) → (Lambda resizer, Module 07)
#   bucket ─EventBridge (all events)→ rule "large upload" → SQS large-uploads (review queue)
#   request metrics on the upload prefix + 5xx alarm, SQS age alarm
# 💰 Notifications free · SQS 1M requests/month free · EventBridge $1/M events · request metrics ~$0.30/metric/month

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  name       = "${var.project}-${var.environment}"
  alarm_acts = var.alarm_sns_topic_arn != "" ? [var.alarm_sns_topic_arn] : []
}

resource "aws_s3_bucket" "images" {
  bucket        = "${local.name}-images-${local.account_id}-${var.region}"
  force_destroy = var.force_destroy
}

resource "aws_s3_bucket_public_access_block" "images" {
  bucket                  = aws_s3_bucket.images.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ---------------------------------------------------------------- queues
resource "aws_sqs_queue" "resize_dlq" {
  name                      = "${local.name}-image-resize-dlq"
  message_retention_seconds = 1209600 # 14 days to investigate poison messages
  sqs_managed_sse_enabled   = true
}

resource "aws_sqs_queue" "resize" {
  name                       = "${local.name}-image-resize"
  visibility_timeout_seconds = 180 # >= 6x the resizer Lambda timeout (30 s)
  message_retention_seconds  = 345600
  sqs_managed_sse_enabled    = true
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.resize_dlq.arn
    maxReceiveCount     = 5
  })
}

resource "aws_sqs_queue" "large_uploads" {
  name                    = "${local.name}-large-uploads"
  sqs_managed_sse_enabled = true
}

# Only S3, only from THIS bucket in THIS account (stops the confused deputy problem).
data "aws_iam_policy_document" "resize_queue" {
  statement {
    sid       = "AllowS3FromImagesBucket"
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.resize.arn]
    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_s3_bucket.images.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_sqs_queue_policy" "resize" {
  queue_url = aws_sqs_queue.resize.id
  policy    = data.aws_iam_policy_document.resize_queue.json
}

# ---------------------------------------------------------------- S3 → SQS + EventBridge
resource "aws_s3_bucket_notification" "uploads" {
  bucket      = aws_s3_bucket.images.id
  eventbridge = true # also send every event to the default EventBridge bus

  queue {
    id            = "uploads-to-sqs"
    queue_arn     = aws_sqs_queue.resize.arn
    events        = ["s3:ObjectCreated:*"]
    filter_prefix = var.upload_prefix
    filter_suffix = var.upload_suffix
  }

  # S3 validates the destination when the notification is created: policy first.
  depends_on = [aws_sqs_queue_policy.resize]
}

# EventBridge: uploads bigger than large_upload_bytes go to a review queue.
resource "aws_cloudwatch_event_rule" "large_upload" {
  name        = "${local.name}-large-image-upload"
  description = "Uploads above ${var.large_upload_bytes} bytes under ${var.upload_prefix}"
  event_pattern = jsonencode({
    source      = ["aws.s3"]
    detail-type = ["Object Created"]
    detail = {
      bucket = { name = [aws_s3_bucket.images.id] }
      object = {
        key  = [{ prefix = var.upload_prefix }]
        size = [{ numeric = [">", var.large_upload_bytes] }]
      }
    }
  })
}

resource "aws_cloudwatch_event_target" "large_upload" {
  rule = aws_cloudwatch_event_rule.large_upload.name
  arn  = aws_sqs_queue.large_uploads.arn
}

data "aws_iam_policy_document" "large_queue" {
  statement {
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.large_uploads.arn]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_cloudwatch_event_rule.large_upload.arn]
    }
  }
}

resource "aws_sqs_queue_policy" "large_uploads" {
  queue_url = aws_sqs_queue.large_uploads.id
  policy    = data.aws_iam_policy_document.large_queue.json
}

# ---------------------------------------------------------------- monitoring
resource "aws_s3_bucket_metric" "uploads" {
  count  = var.enable_request_metrics ? 1 : 0
  bucket = aws_s3_bucket.images.id
  name   = "uploads"
  filter {
    prefix = var.upload_prefix
  }
}

resource "aws_cloudwatch_metric_alarm" "s3_5xx" {
  count               = var.enable_request_metrics ? 1 : 0
  alarm_name          = "${local.name}-images-5xx"
  alarm_description   = "S3 5xx (incl. 503 SlowDown) on ${var.upload_prefix}: check key spread and SDK retries"
  namespace           = "AWS/S3"
  metric_name         = "5xxErrors"
  dimensions          = { BucketName = aws_s3_bucket.images.id, FilterId = "uploads" }
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 5
  threshold           = 50
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_acts
}

resource "aws_cloudwatch_metric_alarm" "resize_lag" {
  alarm_name          = "${local.name}-image-resize-lag"
  alarm_description   = "Oldest upload waiting > 2 minutes: the resizer is falling behind"
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateAgeOfOldestMessage"
  dimensions          = { QueueName = aws_sqs_queue.resize.name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 3
  threshold           = 120
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_acts
}

resource "aws_cloudwatch_metric_alarm" "resize_dlq" {
  alarm_name          = "${local.name}-image-resize-dlq"
  alarm_description   = "Messages in the DLQ: some uploads failed 5 times"
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = aws_sqs_queue.resize_dlq.name }
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_acts
}
