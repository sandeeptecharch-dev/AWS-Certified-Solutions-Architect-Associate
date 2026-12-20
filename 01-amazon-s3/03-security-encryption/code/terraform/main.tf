# ShopFast invoices bucket: the most sensitive bucket in the company (names, addresses, amounts).
#   - SSE-KMS with a customer managed key + Bucket Key
#   - Bucket policy: TLS only, our KMS key only, only listed roles, access via access points delegated
#   - Finance access point limited to invoices/ (read only)
# 💰 Bucket/policies/access point: $0. KMS: $0.03 per 10,000 requests (Bucket Key cuts ~99 %).

data "aws_caller_identity" "current" {}

locals {
  account_id    = data.aws_caller_identity.current.account_id
  bucket_name   = "${var.project}-${var.environment}-invoices-${local.account_id}-${var.region}"
  allowed_roles = distinct(concat(var.writer_role_arns, var.reader_role_arns, var.admin_role_arns))
}

resource "aws_s3_bucket" "invoices" {
  bucket        = local.bucket_name
  force_destroy = var.force_destroy
  tags = {
    DataClass = "confidential-pii"
  }
}

resource "aws_s3_bucket_ownership_controls" "invoices" {
  bucket = aws_s3_bucket.invoices.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "invoices" {
  bucket                  = aws_s3_bucket.invoices.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "invoices" {
  bucket = aws_s3_bucket.invoices.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "invoices" {
  bucket = aws_s3_bucket.invoices.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.kms_key_arn
    }
    bucket_key_enabled = true # ~99 % fewer KMS calls
  }
}

data "aws_iam_policy_document" "invoices" {
  # 1. HTTPS only.
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.invoices.arn, "${aws_s3_bucket.invoices.arn}/*"]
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

  # 2. Uploads that ask for a different KMS key are refused. ("IfExists": uploads that
  #    don't name a key get the bucket default, which is our key.)
  statement {
    sid       = "DenyWrongKmsKey"
    effect    = "Deny"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.invoices.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "StringNotEqualsIfExists"
      variable = "s3:x-amz-server-side-encryption-aws-kms-key-id"
      values   = [var.kms_key_arn]
    }
  }

  # 3. Nobody except the listed roles touches objects directly, even if their IAM policy says s3:*.
  #    Requests through our own access points are exempt (the access point policy decides).
  statement {
    sid       = "DenyEveryoneElse"
    effect    = "Deny"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:DeleteObjectVersion"]
    resources = ["${aws_s3_bucket.invoices.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "ArnNotLike"
      variable = "aws:PrincipalArn"
      values   = local.allowed_roles
    }
    condition {
      test     = "StringNotEquals"
      variable = "s3:DataAccessPointAccount"
      values   = [local.account_id]
    }
  }

  # 4. Writers may write, readers may read (same account: this is enough even without IAM).
  statement {
    sid       = "AllowWriters"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.invoices.arn}/invoices/*"]
    principals {
      type        = "AWS"
      identifiers = var.writer_role_arns
    }
  }

  dynamic "statement" {
    for_each = length(var.reader_role_arns) > 0 ? [1] : []
    content {
      sid       = "AllowReaders"
      actions   = ["s3:GetObject"]
      resources = ["${aws_s3_bucket.invoices.arn}/invoices/*"]
      principals {
        type        = "AWS"
        identifiers = var.reader_role_arns
      }
    }
  }

  # 5. Delegate access control to access points owned by this account.
  statement {
    sid       = "DelegateToOwnAccessPoints"
    actions   = ["s3:GetObject", "s3:ListBucket"]
    resources = [aws_s3_bucket.invoices.arn, "${aws_s3_bucket.invoices.arn}/*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.account_id}:root"]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:DataAccessPointAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_s3_bucket_policy" "invoices" {
  bucket     = aws_s3_bucket.invoices.id
  policy     = data.aws_iam_policy_document.invoices.json
  depends_on = [aws_s3_bucket_public_access_block.invoices]
}

# ---------------------------------------------------------------------------
# Finance access point: its own endpoint + its own small policy (read invoices/ only).
# ---------------------------------------------------------------------------
resource "aws_s3_access_point" "finance" {
  count  = length(var.finance_role_arns) > 0 ? 1 : 0
  bucket = aws_s3_bucket.invoices.id
  name   = "${var.project}-${var.environment}-finance"

  public_access_block_configuration {
    block_public_acls       = true
    block_public_policy     = true
    ignore_public_acls      = true
    restrict_public_buckets = true
  }
}

data "aws_iam_policy_document" "finance_ap" {
  count = length(var.finance_role_arns) > 0 ? 1 : 0

  statement {
    sid       = "FinanceReadInvoices"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_access_point.finance[0].arn}/object/invoices/*"]
    principals {
      type        = "AWS"
      identifiers = var.finance_role_arns
    }
  }

  statement {
    sid       = "FinanceListInvoices"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_access_point.finance[0].arn]
    principals {
      type        = "AWS"
      identifiers = var.finance_role_arns
    }
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["invoices/*"]
    }
  }
}

resource "aws_s3control_access_point_policy" "finance" {
  count            = length(var.finance_role_arns) > 0 ? 1 : 0
  access_point_arn = aws_s3_access_point.finance[0].arn
  policy           = data.aws_iam_policy_document.finance_ap[0].json
}
