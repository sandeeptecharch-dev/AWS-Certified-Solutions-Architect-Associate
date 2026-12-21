# ShopFast AWS Config: "what does every resource look like, what did it look like, is it allowed?"
#   - Configuration recorder (continuous, optional daily override) + delivery channel to S3
#   - 10 managed rules: SSH, public S3, TLS-only S3, encrypted EBS, IMDSv2, SSM-managed EC2,
#     CloudTrail on + validated, required tags
#   - Auto-remediation: restricted-ssh -> SSM Automation AWS-DisableIncomingSSHOnPort22
#   - EventBridge: any NON_COMPLIANT change -> SNS (readable message)
# 💰 $0.003 per configuration item recorded (continuous), $0.012 per daily CI,
#    $0.001 per rule evaluation (first 100,000/month), Automation $0.002 per step, S3 cents.

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  account_id  = data.aws_caller_identity.current.account_id
  partition   = data.aws_partition.current.partition
  name        = "${var.project}-${var.environment}"
  bucket_name = "${var.project}-config-${local.account_id}-${var.region}"
  config_role = "arn:${local.partition}:iam::${local.account_id}:role/aws-service-role/config.amazonaws.com/AWSServiceRoleForConfig"
}

# ---------------------------------------------------------------------------
# Service-linked role (one per account; often already exists)
# ---------------------------------------------------------------------------
resource "aws_iam_service_linked_role" "config" {
  count            = var.create_service_linked_role ? 1 : 0
  aws_service_name = "config.amazonaws.com"
}

# ---------------------------------------------------------------------------
# S3 bucket for configuration history and snapshots
# ---------------------------------------------------------------------------
resource "aws_s3_bucket" "config" {
  bucket        = local.bucket_name
  force_destroy = var.environment == "lab"
  tags          = { Name = local.bucket_name, DataClass = "audit" }
}

resource "aws_s3_bucket_public_access_block" "config" {
  bucket                  = aws_s3_bucket.config.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "config" {
  bucket = aws_s3_bucket.config.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_versioning" "config" {
  bucket = aws_s3_bucket.config.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "config" {
  bucket = aws_s3_bucket.config.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256" # SSE-KMS works too, but the Config role then needs the key in its policy
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "config" {
  bucket = aws_s3_bucket.config.id
  rule {
    id     = "config-history"
    status = "Enabled"
    filter {
      prefix = "config/"
    }
    transition {
      days          = 90
      storage_class = "GLACIER_IR"
    }
    expiration {
      days = 2557 # ~7 years
    }
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }
  depends_on = [aws_s3_bucket_versioning.config]
}

data "aws_iam_policy_document" "config_bucket" {
  statement {
    sid       = "AWSConfigBucketPermissionsCheck"
    actions   = ["s3:GetBucketAcl", "s3:ListBucket"]
    resources = [aws_s3_bucket.config.arn]
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }

  statement {
    sid       = "AWSConfigBucketDelivery"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.config.arn}/config/AWSLogs/${local.account_id}/Config/*"]
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.config.arn, "${aws_s3_bucket.config.arn}/*"]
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

resource "aws_s3_bucket_policy" "config" {
  bucket     = aws_s3_bucket.config.id
  policy     = data.aws_iam_policy_document.config_bucket.json
  depends_on = [aws_s3_bucket_public_access_block.config]
}

# ---------------------------------------------------------------------------
# Recorder + delivery channel (ONE customer-managed recorder per account per Region)
# ---------------------------------------------------------------------------
resource "aws_config_configuration_recorder" "this" {
  name     = "default"
  role_arn = local.config_role

  recording_group {
    all_supported                 = var.record_all_resource_types
    include_global_resource_types = var.record_all_resource_types ? var.include_global_resources : false
    resource_types                = var.record_all_resource_types ? null : var.resource_types

    recording_strategy {
      use_only = var.record_all_resource_types ? "ALL_SUPPORTED_RESOURCE_TYPES" : "INCLUSION_BY_RESOURCE_TYPES"
    }
  }

  recording_mode {
    recording_frequency = "CONTINUOUS" # security-relevant types: every change, within minutes

    dynamic "recording_mode_override" {
      for_each = length(var.daily_resource_types) > 0 ? [1] : []
      content {
        description         = "Noisy types: one CI per day is enough"
        recording_frequency = "DAILY"
        resource_types      = var.daily_resource_types
      }
    }
  }

  depends_on = [aws_iam_service_linked_role.config]
}

resource "aws_config_delivery_channel" "this" {
  name           = "default"
  s3_bucket_name = aws_s3_bucket.config.bucket
  s3_key_prefix  = "config"

  snapshot_delivery_properties {
    delivery_frequency = var.snapshot_frequency
  }

  depends_on = [aws_config_configuration_recorder.this, aws_s3_bucket_policy.config]
}

resource "aws_config_configuration_recorder_status" "this" {
  name       = aws_config_configuration_recorder.this.name
  is_enabled = true
  depends_on = [aws_config_delivery_channel.this]
}

# ---------------------------------------------------------------------------
# Managed rules (AWS writes and maintains the logic; we pick and scope them)
# ---------------------------------------------------------------------------
locals {
  rules = {
    "restricted-ssh" = {
      identifier = "INCOMING_SSH_DISABLED", scope = ["AWS::EC2::SecurityGroup"], periodic = false, input = null
    }
    "s3-bucket-public-read-prohibited" = {
      identifier = "S3_BUCKET_PUBLIC_READ_PROHIBITED", scope = ["AWS::S3::Bucket"], periodic = false, input = null
    }
    "s3-bucket-ssl-requests-only" = {
      identifier = "S3_BUCKET_SSL_REQUESTS_ONLY", scope = ["AWS::S3::Bucket"], periodic = false, input = null
    }
    "encrypted-volumes" = {
      identifier = "ENCRYPTED_VOLUMES", scope = ["AWS::EC2::Volume"], periodic = false, input = null
    }
    "ec2-imdsv2-check" = {
      identifier = "EC2_IMDSV2_CHECK", scope = ["AWS::EC2::Instance"], periodic = false, input = null
    }
    "ec2-instance-managed-by-systems-manager" = {
      identifier = "EC2_INSTANCE_MANAGED_BY_SSM", scope = ["AWS::EC2::Instance"], periodic = false, input = null
    }
    "cloudtrail-enabled" = {
      identifier = "CLOUD_TRAIL_ENABLED", scope = [], periodic = true, input = null
    }
    "multi-region-cloudtrail-enabled" = {
      identifier = "MULTI_REGION_CLOUD_TRAIL_ENABLED", scope = [], periodic = true, input = null
    }
    "cloud-trail-log-file-validation-enabled" = {
      identifier = "CLOUD_TRAIL_LOG_FILE_VALIDATION_ENABLED", scope = [], periodic = true, input = null
    }
    "required-tags" = {
      identifier = "REQUIRED_TAGS"
      scope      = ["AWS::EC2::Instance", "AWS::EC2::SecurityGroup", "AWS::EC2::Volume", "AWS::S3::Bucket"]
      periodic   = false
      input      = { for i, k in var.required_tags : "tag${i + 1}Key" => k }
    }
  }
}

resource "aws_config_config_rule" "managed" {
  for_each = local.rules
  name     = "${var.project}-${each.key}"

  source {
    owner             = "AWS"
    source_identifier = each.value.identifier
  }

  dynamic "scope" {
    for_each = length(each.value.scope) > 0 ? [1] : []
    content {
      compliance_resource_types = each.value.scope
    }
  }

  # Periodic rules check the account on a timer instead of on a configuration change.
  maximum_execution_frequency = each.value.periodic ? "TwentyFour_Hours" : null
  input_parameters            = each.value.input == null ? null : jsonencode(each.value.input)

  depends_on = [aws_config_configuration_recorder_status.this]
}

# ---------------------------------------------------------------------------
# Auto-remediation: close 0.0.0.0/0 on port 22 within minutes
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "remediation_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ssm.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "remediation" {
  count              = var.auto_remediate_ssh ? 1 : 0
  name               = "${local.name}-config-remediation"
  assume_role_policy = data.aws_iam_policy_document.remediation_trust.json
  description        = "Used by SSM Automation when AWS Config remediates a non-compliant resource"
}

resource "aws_iam_role_policy" "remediation" {
  count = var.auto_remediate_ssh ? 1 : 0
  name  = "revoke-open-ssh"
  role  = aws_iam_role.remediation[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["ec2:DescribeSecurityGroups", "ec2:RevokeSecurityGroupIngress"]
      Resource = "*"
    }]
  })
}

resource "aws_config_remediation_configuration" "restricted_ssh" {
  count            = var.auto_remediate_ssh ? 1 : 0
  config_rule_name = aws_config_config_rule.managed["restricted-ssh"].name
  target_type      = "SSM_DOCUMENT"
  target_id        = "AWS-DisableIncomingSSHOnPort22" # AWS-owned Automation runbook
  resource_type    = "AWS::EC2::SecurityGroup"

  parameter {
    name         = "AutomationAssumeRole"
    static_value = aws_iam_role.remediation[0].arn
  }
  parameter {
    name           = "SecurityGroupIds"
    resource_value = "RESOURCE_ID" # Config passes the non-compliant SG's ID
  }

  automatic                  = true
  maximum_automatic_attempts = 3
  retry_attempt_seconds      = 60

  execution_controls {
    ssm_controls {
      concurrent_execution_rate_percentage = 25
      error_percentage                     = 20
    }
  }
}

# ---------------------------------------------------------------------------
# Alerts: NON_COMPLIANT -> EventBridge -> SNS
# ---------------------------------------------------------------------------
resource "aws_sns_topic" "compliance" {
  name = "${local.name}-config-compliance"
}

data "aws_iam_policy_document" "compliance_topic" {
  statement {
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.compliance.arn]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "compliance" {
  arn    = aws_sns_topic.compliance.arn
  policy = data.aws_iam_policy_document.compliance_topic.json
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.compliance.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_cloudwatch_event_rule" "non_compliant" {
  name        = "${local.name}-config-non-compliant"
  description = "A resource became NON_COMPLIANT with a ShopFast Config rule"
  event_pattern = jsonencode({
    source        = ["aws.config"]
    "detail-type" = ["Config Rules Compliance Change"]
    detail = {
      messageType         = ["ComplianceChangeNotification"]
      newEvaluationResult = { complianceType = ["NON_COMPLIANT"] }
      configRuleName      = [{ prefix = "${var.project}-" }]
    }
  })
}

resource "aws_cloudwatch_event_target" "non_compliant" {
  rule      = aws_cloudwatch_event_rule.non_compliant.name
  target_id = "sns"
  arn       = aws_sns_topic.compliance.arn

  input_transformer {
    input_paths = {
      rule     = "$.detail.configRuleName"
      type     = "$.detail.resourceType"
      resource = "$.detail.resourceId"
      region   = "$.detail.awsRegion"
    }
    input_template = "\"NON_COMPLIANT: <type> <resource> broke rule <rule> in <region>. Who changed it? CloudTrail event history, Resource name = <resource>.\""
  }
}
