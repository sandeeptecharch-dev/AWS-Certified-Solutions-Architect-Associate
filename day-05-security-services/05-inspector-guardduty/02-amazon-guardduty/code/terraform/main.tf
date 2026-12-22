# ShopFast Amazon GuardDuty: detector + protection plans, long-term export to S3,
# alerts for High and Critical findings, and a responder that isolates a hacked instance.

data "aws_caller_identity" "current" {}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  detector_arn = aws_guardduty_detector.this.arn
}

# ---------- 1. Detector (one per account per Region) ----------
resource "aws_guardduty_detector" "this" {
  enable                       = true
  finding_publishing_frequency = "FIFTEEN_MINUTES" # repeat findings; new ones arrive in near real time
}

resource "aws_guardduty_detector_feature" "plan" {
  # List every plan, so the ones you did not choose are explicitly off.
  for_each    = toset(["S3_DATA_EVENTS", "EKS_AUDIT_LOGS", "EBS_MALWARE_PROTECTION", "RDS_LOGIN_EVENTS", "LAMBDA_NETWORK_LOGS"])
  detector_id = aws_guardduty_detector.this.id
  name        = each.key
  status      = contains(var.protection_plans, each.key) ? "ENABLED" : "DISABLED"
}

resource "aws_guardduty_detector_feature" "runtime" {
  detector_id = aws_guardduty_detector.this.id
  name        = "RUNTIME_MONITORING"
  status      = var.runtime_monitoring ? "ENABLED" : "DISABLED"

  # GuardDuty installs and updates the agent for you.
  dynamic "additional_configuration" {
    for_each = ["EKS_ADDON_MANAGEMENT", "ECS_FARGATE_AGENT_MANAGEMENT", "EC2_AGENT_MANAGEMENT"]
    content {
      name   = additional_configuration.value
      status = var.runtime_monitoring ? "ENABLED" : "DISABLED"
    }
  }
}

# ---------- 2. Key for the export bucket and the alert topic ----------
resource "aws_kms_key" "findings" {
  description             = "Encrypts GuardDuty findings and alerts"
  enable_key_rotation     = true
  deletion_window_in_days = 7
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountAdministration"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${local.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "GuardDutyExport"
        Effect    = "Allow"
        Principal = { Service = "guardduty.amazonaws.com" }
        Action    = "kms:GenerateDataKey"
        Resource  = "*"
        Condition = { StringEquals = {
          "aws:SourceAccount" = local.account_id
          "aws:SourceArn"     = local.detector_arn
        } }
      },
      {
        Sid       = "EventBridgePublishesToEncryptedTopic"
        Effect    = "Allow"
        Principal = { Service = "events.amazonaws.com" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey*"]
        Resource  = "*"
        Condition = { StringEquals = { "aws:SourceAccount" = local.account_id } }
      }
    ]
  })
}

# ---------- 3. Export findings to S3 (GuardDuty keeps only 90 days) ----------
resource "aws_s3_bucket" "findings" {
  bucket        = "${var.project}-guardduty-${local.account_id}-${var.region}"
  force_destroy = var.force_destroy_bucket
}

resource "aws_s3_bucket_public_access_block" "findings" {
  bucket                  = aws_s3_bucket.findings.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "findings" {
  bucket = aws_s3_bucket.findings.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "findings" {
  bucket = aws_s3_bucket.findings.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.findings.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "findings" {
  bucket = aws_s3_bucket.findings.id
  rule {
    id     = "expire-old-findings"
    status = "Enabled"
    filter {}
    expiration {
      days = var.findings_retention_days
    }
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }
  depends_on = [aws_s3_bucket_versioning.findings]
}

resource "aws_s3_bucket_policy" "findings" {
  bucket = aws_s3_bucket.findings.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "GuardDutyBucketLocation"
        Effect    = "Allow"
        Principal = { Service = "guardduty.amazonaws.com" }
        Action    = "s3:GetBucketLocation"
        Resource  = aws_s3_bucket.findings.arn
        Condition = { StringEquals = {
          "aws:SourceAccount" = local.account_id
          "aws:SourceArn"     = local.detector_arn
        } }
      },
      {
        Sid       = "GuardDutyPutFindings"
        Effect    = "Allow"
        Principal = { Service = "guardduty.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.findings.arn}/*"
        Condition = { StringEquals = {
          "aws:SourceAccount" = local.account_id
          "aws:SourceArn"     = local.detector_arn
        } }
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.findings.arn, "${aws_s3_bucket.findings.arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      }
    ]
  })
  depends_on = [aws_s3_bucket_public_access_block.findings]
}

resource "aws_guardduty_publishing_destination" "s3" {
  detector_id     = aws_guardduty_detector.this.id
  destination_arn = aws_s3_bucket.findings.arn
  kms_key_arn     = aws_kms_key.findings.arn

  depends_on = [aws_s3_bucket_policy.findings]
}

# ---------- 4. Alert on High and Critical ----------
resource "aws_cloudwatch_event_rule" "high" {
  name        = "${var.project}-guardduty-high"
  description = "GuardDuty findings with severity >= ${var.alert_min_severity}"
  event_pattern = jsonencode({
    source        = ["aws.guardduty"]
    "detail-type" = ["GuardDuty Finding"]
    detail        = { severity = [{ numeric = [">=", var.alert_min_severity] }] }
  })
}

resource "aws_sns_topic" "alerts" {
  name              = "${var.project}-guardduty-alerts"
  kms_master_key_id = aws_kms_key.findings.id
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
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
      Condition = { ArnEquals = { "aws:SourceArn" = aws_cloudwatch_event_rule.high.arn } }
    }]
  })
}

resource "aws_cloudwatch_event_target" "sns" {
  rule = aws_cloudwatch_event_rule.high.name
  arn  = aws_sns_topic.alerts.arn

  input_transformer {
    input_paths = {
      type     = "$.detail.type"
      severity = "$.detail.severity"
      title    = "$.detail.title"
      account  = "$.detail.accountId"
      region   = "$.detail.region"
      id       = "$.detail.id"
    }
    input_template = "\"GuardDuty severity <severity>: <title>. Type: <type>. Account <account>, Region <region>. Finding ID: <id>.\""
  }
}

# ---------- 5. Responder: isolate a hacked EC2 instance ----------
# An empty security group per VPC: no inbound rules, no outbound rules.
resource "aws_security_group" "quarantine" {
  for_each    = var.quarantine_vpc_ids
  name        = "${var.project}-quarantine"
  description = "No traffic in or out. Used by the GuardDuty responder."
  vpc_id      = each.value

  # Terraform removes the default allow-all egress rule when no egress block is given.
  tags = { Name = "${var.project}-quarantine", Purpose = "quarantine" }
}

data "archive_file" "responder" {
  type        = "zip"
  source_file = "${path.module}/lambda/responder.py"
  output_path = "${path.module}/.build/responder.zip"
}

resource "aws_cloudwatch_log_group" "responder" {
  name              = "/aws/lambda/${var.project}-guardduty-responder"
  retention_in_days = 30
}

resource "aws_iam_role" "responder" {
  name = "${var.project}-guardduty-responder"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

data "aws_iam_policy_document" "responder" {
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.responder.arn}:*"]
  }

  statement {
    sid       = "Look" # Describe calls do not support resource-level permissions
    actions   = ["ec2:DescribeInstances"]
    resources = ["*"]
  }

  # The "act" permissions exist only when you named at least one VPC.
  dynamic "statement" {
    for_each = length(var.quarantine_vpc_ids) > 0 ? [1] : []
    content {
      sid       = "TouchOnlyOptedInInstances"
      actions   = ["ec2:ModifyInstanceAttribute", "ec2:CreateTags"]
      resources = ["arn:aws:ec2:${var.region}:${local.account_id}:instance/*"]
      condition {
        test     = "StringEquals"
        variable = "aws:ResourceTag/AutoIsolate"
        values   = ["true"]
      }
    }
  }

  dynamic "statement" {
    for_each = length(var.quarantine_vpc_ids) > 0 ? [1] : []
    content {
      sid       = "AttachOnlyTheQuarantineGroup"
      actions   = ["ec2:ModifyInstanceAttribute"]
      resources = [for sg in aws_security_group.quarantine : sg.arn]
    }
  }

  dynamic "statement" {
    for_each = length(var.quarantine_vpc_ids) > 0 ? [1] : []
    content {
      sid     = "SnapshotForEvidence"
      actions = ["ec2:CreateSnapshot"]
      resources = [
        "arn:aws:ec2:${var.region}:${local.account_id}:volume/*",
        "arn:aws:ec2:${var.region}::snapshot/*",
      ]
    }
  }

  dynamic "statement" {
    for_each = length(var.quarantine_vpc_ids) > 0 ? [1] : []
    content {
      sid       = "TagNewSnapshots"
      actions   = ["ec2:CreateTags"]
      resources = ["arn:aws:ec2:${var.region}::snapshot/*"]
      condition {
        test     = "StringEquals"
        variable = "ec2:CreateAction"
        values   = ["CreateSnapshot"]
      }
    }
  }
}

resource "aws_iam_role_policy" "responder" {
  name   = "isolate-instance"
  role   = aws_iam_role.responder.id
  policy = data.aws_iam_policy_document.responder.json
}

resource "aws_lambda_function" "responder" {
  function_name    = "${var.project}-guardduty-responder"
  role             = aws_iam_role.responder.arn
  runtime          = "python3.13"
  architectures    = ["arm64"]
  handler          = "responder.handler"
  filename         = data.archive_file.responder.output_path
  source_code_hash = data.archive_file.responder.output_base64sha256
  timeout          = 60

  environment {
    variables = {
      DRY_RUN        = tostring(var.responder_dry_run)
      QUARANTINE_SGS = jsonencode({ for vpc, sg in aws_security_group.quarantine : vpc => sg.id })
    }
  }

  depends_on = [aws_cloudwatch_log_group.responder, aws_iam_role_policy.responder]
}

resource "aws_cloudwatch_event_target" "responder" {
  rule = aws_cloudwatch_event_rule.high.name
  arn  = aws_lambda_function.responder.arn
}

resource "aws_lambda_permission" "eventbridge" {
  statement_id  = "AllowGuardDutyRule"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.responder.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.high.arn
}
