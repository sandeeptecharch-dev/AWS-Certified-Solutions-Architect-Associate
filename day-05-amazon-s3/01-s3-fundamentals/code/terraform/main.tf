# ShopFast baseline bucket: the settings EVERY bucket should have.
# 💰 Storage $0.025/GB-month (Standard, Mumbai) + requests. An empty bucket costs $0.

data "aws_caller_identity" "current" {}

locals {
  # Account ID + Region in the name = unique worldwide without random suffixes.
  bucket_name = "${var.project}-${var.environment}-${var.bucket_purpose}-${data.aws_caller_identity.current.account_id}-${var.region}"
  use_kms     = var.kms_key_arn != ""
}

resource "aws_s3_bucket" "this" {
  bucket        = local.bucket_name
  force_destroy = var.force_destroy

  tags = {
    Name      = local.bucket_name
    DataClass = "internal"
  }
}

# ACLs off: the bucket owner owns every object, access is decided only by policies.
resource "aws_s3_bucket_ownership_controls" "this" {
  bucket = aws_s3_bucket.this.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# No public access, ever. Public content goes through CloudFront + OAC (lesson 4.1.5).
resource "aws_s3_bucket_public_access_block" "this" {
  bucket                  = aws_s3_bucket.this.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Default encryption: SSE-KMS with a Bucket Key (fewer KMS calls) or SSE-S3.
# SSE-C (customer-provided keys) is blocked on new buckets since April 2026.
resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = local.use_kms ? "aws:kms" : "AES256"
      kms_master_key_id = local.use_kms ? var.kms_key_arn : null
    }
    bucket_key_enabled = local.use_kms
  }
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id
  versioning_configuration {
    status = var.versioning ? "Enabled" : "Suspended"
  }
}

# Housekeeping every bucket needs. Storage-class rules live in lesson 4.1.2.
resource "aws_s3_bucket_lifecycle_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    id     = "abort-incomplete-multipart"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload {
      days_after_initiation = var.abort_incomplete_mpu_days
    }
  }

  depends_on = [aws_s3_bucket_versioning.this]
}

# Deny any request that is not HTTPS (aws:SecureTransport = false).
data "aws_iam_policy_document" "tls_only" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.this.arn,
      "${aws_s3_bucket.this.arn}/*",
    ]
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

resource "aws_s3_bucket_policy" "this" {
  bucket = aws_s3_bucket.this.id
  policy = data.aws_iam_policy_document.tls_only.json

  # The public access block must exist first, or a policy change can race it.
  depends_on = [aws_s3_bucket_public_access_block.this]
}
