# ShopFast VPC Flow Logs, production pattern:
#   1. ALL traffic  -> S3 (Parquet, hourly Hive partitions, lifecycle)   cheap, for forensics + Athena
#   2. REJECT only  -> CloudWatch Logs (30 days)                         small, for alarms + Logs Insights
#   3. Metric filter "REJECT to the DB port"  -> alarm -> SNS
# 💰 COST (Mumbai): S3 delivery $0.335/GB + $0.058/GB Parquet; CloudWatch Logs $0.67/GB ingested + $0.03/GB-month.
#    A quiet lab VPC writes a few MB per day (cents). A busy production VPC can write TBs: see flow_cost.py.

data "aws_caller_identity" "current" {}

resource "aws_vpc" "lab" {
  count                = var.vpc_id == null ? 1 : 0
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${local.prefix}-flowlogs-lab" }
}

locals {
  vpc_id     = var.vpc_id != null ? var.vpc_id : aws_vpc.lab[0].id
  prefix     = "${var.project}-${var.environment}"
  account_id = data.aws_caller_identity.current.account_id

  # Custom format: the 14 default (v2) fields FIRST, so tools that expect the default order still work,
  # then the fields that answer real questions. Keep this list short: every field costs bytes.
  fields = [
    "version", "account-id", "interface-id", "srcaddr", "dstaddr", "srcport", "dstport", "protocol",
    "packets", "bytes", "start", "end", "action", "log-status",
    "vpc-id", "subnet-id", "instance-id", "tcp-flags", "pkt-srcaddr", "pkt-dstaddr",
    "az-id", "flow-direction", "traffic-path", "pkt-dst-aws-service",
  ]
  log_format = join(" ", [for f in local.fields : "$${${f}}"])
}

# =========================== 1. ALL -> S3 ====================================================
resource "aws_s3_bucket" "flow_logs" {
  bucket = "${local.prefix}-flowlogs-${local.account_id}-${var.region}"
  tags   = { Name = "${local.prefix}-flowlogs", DataClass = "security-logs" }
}

resource "aws_s3_bucket_public_access_block" "flow_logs" {
  bucket                  = aws_s3_bucket.flow_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "flow_logs" {
  bucket = aws_s3_bucket.flow_logs.id
  rule {
    object_ownership = "BucketOwnerEnforced" # ACLs off; the bucket owner owns every log object
  }
}

resource "aws_s3_bucket_versioning" "flow_logs" {
  bucket = aws_s3_bucket.flow_logs.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "flow_logs" {
  bucket = aws_s3_bucket.flow_logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256" # SSE-S3. For SSE-KMS, the key policy must allow delivery.logs.amazonaws.com.
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "flow_logs" {
  bucket = aws_s3_bucket.flow_logs.id
  rule {
    id     = "tier-then-expire"
    status = "Enabled"
    filter {}
    transition {
      days          = var.s3_glacier_after_days
      storage_class = "GLACIER_IR"
    }
    expiration {
      days = var.s3_expire_after_days
    }
    noncurrent_version_expiration {
      noncurrent_days = 7
    }
  }
}

# Only the log delivery service may write, only for this account and only for flow logs from this Region.
data "aws_iam_policy_document" "flow_logs_bucket" {
  statement {
    sid = "AWSLogDeliveryWrite"
    principals {
      type        = "Service"
      identifiers = ["delivery.logs.amazonaws.com"]
    }
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.flow_logs.arn}/${var.environment}/AWSLogs/*"] # plain or Hive-style (aws-account-id=...) prefixes
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:logs:${var.region}:${local.account_id}:*"]
    }
  }
  statement {
    sid = "AWSLogDeliveryAclCheck"
    principals {
      type        = "Service"
      identifiers = ["delivery.logs.amazonaws.com"]
    }
    actions   = ["s3:GetBucketAcl", "s3:ListBucket"]
    resources = [aws_s3_bucket.flow_logs.arn]
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
  statement {
    sid    = "DenyInsecureTransport"
    effect = "Deny"
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.flow_logs.arn, "${aws_s3_bucket.flow_logs.arn}/*"]
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "flow_logs" {
  bucket     = aws_s3_bucket.flow_logs.id
  policy     = data.aws_iam_policy_document.flow_logs_bucket.json
  depends_on = [aws_s3_bucket_public_access_block.flow_logs]
}

resource "aws_flow_log" "all_to_s3" {
  vpc_id                   = local.vpc_id
  traffic_type             = "ALL"
  log_destination_type     = "s3"
  log_destination          = "${aws_s3_bucket.flow_logs.arn}/${var.environment}/"
  max_aggregation_interval = var.aggregation_interval
  log_format               = local.log_format

  destination_options {
    file_format                = "parquet"
    hive_compatible_partitions = true
    per_hour_partition         = true
  }

  tags       = { Name = "${local.prefix}-all-to-s3" }
  depends_on = [aws_s3_bucket_policy.flow_logs]
}

# =========================== 2. REJECT -> CloudWatch Logs ====================================
resource "aws_cloudwatch_log_group" "rejects" {
  name              = "/${var.project}/${var.environment}/vpc-flow-rejects"
  retention_in_days = var.cwl_retention_days # never leave flow logs on "Never expire"
}

data "aws_iam_policy_document" "flow_logs_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["vpc-flow-logs.amazonaws.com"]
    }
    # Confused-deputy protection: only flow logs in THIS account may use the role.
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:ec2:${var.region}:${local.account_id}:vpc-flow-log/*"]
    }
  }
}

resource "aws_iam_role" "flow_logs" {
  name               = "${local.prefix}-flowlogs-to-cwl"
  assume_role_policy = data.aws_iam_policy_document.flow_logs_assume.json
}

# Least privilege: write to THIS log group only.
data "aws_iam_policy_document" "flow_logs_write" {
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
    resources = ["${aws_cloudwatch_log_group.rejects.arn}:*"]
  }
}

resource "aws_iam_role_policy" "flow_logs" {
  name   = "write-to-reject-log-group"
  role   = aws_iam_role.flow_logs.id
  policy = data.aws_iam_policy_document.flow_logs_write.json
}

resource "aws_flow_log" "rejects_to_cwl" {
  vpc_id                   = local.vpc_id
  traffic_type             = "REJECT"
  log_destination_type     = "cloud-watch-logs"
  log_destination          = aws_cloudwatch_log_group.rejects.arn
  iam_role_arn             = aws_iam_role.flow_logs.arn
  max_aggregation_interval = var.aggregation_interval
  log_format               = local.log_format
  tags                     = { Name = "${local.prefix}-rejects-to-cwl" }
}

# =========================== 3. Alarm: someone knocks on the DB port =========================
# Space-delimited pattern, fields in the same order as local.fields. "..." skips the rest.
resource "aws_cloudwatch_log_metric_filter" "db_rejects" {
  name           = "db-port-rejects"
  log_group_name = aws_cloudwatch_log_group.rejects.name
  pattern        = "[version, account, eni, srcaddr, dstaddr, srcport, dstport=${var.db_port}, protocol=6, packets, bytes, start, end, action=REJECT, ...]"

  metric_transformation {
    name          = "DbPortRejects"
    namespace     = "ShopFast/Network"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_sns_topic" "network_alerts" {
  name              = "${local.prefix}-network-alerts"
  kms_master_key_id = "alias/aws/sns"
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alarm_email == null ? 0 : 1
  topic_arn = aws_sns_topic.network_alerts.arn
  protocol  = "email"
  endpoint  = var.alarm_email
}

resource "aws_cloudwatch_metric_alarm" "db_rejects" {
  alarm_name          = "${local.prefix}-db-port-rejects"
  alarm_description   = "Rejected connections to port ${var.db_port}: something outside the app tier (${join(", ", var.app_cidrs)}) is trying to reach the database. Check Flow Logs and sg-db."
  namespace           = "ShopFast/Network"
  metric_name         = "DbPortRejects"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 5
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.network_alerts.arn]
}
