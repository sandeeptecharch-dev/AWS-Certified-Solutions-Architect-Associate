# ShopFast data-at-rest key: alias/shopfast-data
# 💰 $1/month for the key (+$1/month for each of the first two rotations), $0.03 per 10,000 requests.
#    Nothing is charged while the key is pending deletion.

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  name         = "${var.project}-${var.environment}"
  via_services = [for s in var.via_services : "${s}.${var.region}.amazonaws.com"]
}

# ---------------------------------------------------------------------------
# Key policy: 3 statements = 3 kinds of principal.
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "key_policy" {
  # 1. Account root: lets IAM policies in this account work for this key.
  #    Without it, a broken policy can lock everyone out (only AWS Support can help).
  statement {
    sid       = "EnableIAMPolicies"
    actions   = ["kms:*"]
    resources = ["*"] # in a key policy, "*" means "this key"
    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${local.account_id}:root"]
    }
  }

  # 2. Key administrators: manage, never use.
  statement {
    sid = "KeyAdministrators"
    actions = [
      "kms:Create*", "kms:Describe*", "kms:Enable*", "kms:List*", "kms:Put*",
      "kms:Update*", "kms:Revoke*", "kms:Disable*", "kms:Get*", "kms:Delete*",
      "kms:TagResource", "kms:UntagResource", "kms:ScheduleKeyDeletion",
      "kms:CancelKeyDeletion", "kms:RotateKeyOnDemand",
    ]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = var.key_admin_role_arns
    }
  }

  # 3. Key users: crypto only, and only when the call comes through an allowed AWS service.
  statement {
    sid = "KeyUsersViaServices"
    actions = [
      "kms:Encrypt", "kms:Decrypt", "kms:ReEncrypt*",
      "kms:GenerateDataKey*", "kms:DescribeKey",
    ]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = var.key_user_role_arns
    }
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = local.via_services
    }
  }

  # 4. Let those services create grants on behalf of the key users (EBS/RDS need this).
  statement {
    sid       = "KeyUsersGrantsForAwsResources"
    actions   = ["kms:CreateGrant", "kms:ListGrants", "kms:RevokeGrant"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = var.key_user_role_arns
    }
    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }
  }
}

resource "aws_kms_key" "data" {
  description              = "ShopFast ${var.environment} data at rest: orders, invoices, secrets"
  key_usage                = "ENCRYPT_DECRYPT"
  customer_master_key_spec = "SYMMETRIC_DEFAULT" # AES-256-GCM inside the HSMs
  enable_key_rotation      = true
  rotation_period_in_days  = var.rotation_period_in_days
  deletion_window_in_days  = var.deletion_window_in_days
  multi_region             = var.multi_region
  policy                   = data.aws_iam_policy_document.key_policy.json

  tags = {
    Name      = "${local.name}-data"
    DataClass = "confidential"
  }
}

resource "aws_kms_alias" "data" {
  name          = "alias/${var.key_alias}"
  target_key_id = aws_kms_key.data.key_id
}

# ---------------------------------------------------------------------------
# Example consumer: invoices bucket with SSE-KMS + Bucket Key
# ---------------------------------------------------------------------------
resource "aws_s3_bucket" "invoices" {
  count         = var.create_invoices_bucket ? 1 : 0
  bucket_prefix = "${local.name}-invoices-" # globally unique name
  force_destroy = var.environment == "lab"  # only labs may be destroyed with objects inside

  tags = {
    Name      = "${local.name}-invoices"
    DataClass = "confidential"
  }
}

resource "aws_s3_bucket_public_access_block" "invoices" {
  count                   = var.create_invoices_bucket ? 1 : 0
  bucket                  = aws_s3_bucket.invoices[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "invoices" {
  count  = var.create_invoices_bucket ? 1 : 0
  bucket = aws_s3_bucket.invoices[0].id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "invoices" {
  count  = var.create_invoices_bucket ? 1 : 0
  bucket = aws_s3_bucket.invoices[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.data.arn
    }
    bucket_key_enabled = true # one data key per bucket per time window: up to 99% fewer KMS calls
  }
}

# Deny plain HTTP, and deny uploads that ask for a different KMS key.
data "aws_iam_policy_document" "invoices_bucket" {
  count = var.create_invoices_bucket ? 1 : 0

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.invoices[0].arn, "${aws_s3_bucket.invoices[0].arn}/*"]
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

  statement {
    sid       = "DenyWrongKmsKey"
    effect    = "Deny"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.invoices[0].arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    # Only fires if the request names a key; requests with no header get the bucket default.
    condition {
      test     = "Null"
      variable = "s3:x-amz-server-side-encryption-aws-kms-key-id"
      values   = ["false"]
    }
    condition {
      test     = "StringNotEquals"
      variable = "s3:x-amz-server-side-encryption-aws-kms-key-id"
      values   = [aws_kms_key.data.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "invoices" {
  count  = var.create_invoices_bucket ? 1 : 0
  bucket = aws_s3_bucket.invoices[0].id
  policy = data.aws_iam_policy_document.invoices_bucket[0].json

  depends_on = [aws_s3_bucket_public_access_block.invoices]
}
