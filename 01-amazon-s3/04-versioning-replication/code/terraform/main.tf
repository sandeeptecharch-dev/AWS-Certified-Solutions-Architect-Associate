# ShopFast DR for product images:
#   source  (Mumbai)    versioned, private, noncurrent cleanup
#   replica (Singapore) versioned, private, Standard-IA replicas, delete markers replicated
#   backup vault (optional) Object Lock with default retention
# 💰 Replication: $0.086/GB Mumbai → Singapore + replica storage + PUTs. RTC +$0.015/GB.

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  base       = "${var.project}-${var.environment}-images-${local.account_id}"
}

# ---------------------------------------------------------------- source (Mumbai)
resource "aws_s3_bucket" "source" {
  bucket        = "${local.base}-${var.region}"
  force_destroy = var.force_destroy
}

resource "aws_s3_bucket_public_access_block" "source" {
  bucket                  = aws_s3_bucket.source.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "source" {
  bucket = aws_s3_bucket.source.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "source" {
  bucket = aws_s3_bucket.source.id
  rule {
    id     = "noncurrent-cleanup"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = var.noncurrent_days
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
  depends_on = [aws_s3_bucket_versioning.source]
}

# ---------------------------------------------------------------- replica (Singapore)
resource "aws_s3_bucket" "replica" {
  provider      = aws.dr
  bucket        = "${local.base}-${var.dr_region}"
  force_destroy = var.force_destroy
}

resource "aws_s3_bucket_public_access_block" "replica" {
  provider                = aws.dr
  bucket                  = aws_s3_bucket.replica.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "replica" {
  provider = aws.dr
  bucket   = aws_s3_bucket.replica.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "replica" {
  provider = aws.dr
  bucket   = aws_s3_bucket.replica.id
  rule {
    id     = "noncurrent-cleanup"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = var.noncurrent_days
    }
  }
  depends_on = [aws_s3_bucket_versioning.replica]
}

# ---------------------------------------------------------------- replication role
data "aws_iam_policy_document" "replication_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "replication" {
  name               = "${var.project}-${var.environment}-s3-replication"
  assume_role_policy = data.aws_iam_policy_document.replication_trust.json
}

data "aws_iam_policy_document" "replication" {
  statement {
    actions   = ["s3:GetReplicationConfiguration", "s3:ListBucket"]
    resources = [aws_s3_bucket.source.arn]
  }
  statement {
    actions   = ["s3:GetObjectVersionForReplication", "s3:GetObjectVersionAcl", "s3:GetObjectVersionTagging"]
    resources = ["${aws_s3_bucket.source.arn}/*"]
  }
  statement {
    actions   = ["s3:ReplicateObject", "s3:ReplicateDelete", "s3:ReplicateTags"]
    resources = ["${aws_s3_bucket.replica.arn}/*"]
  }
}

resource "aws_iam_role_policy" "replication" {
  name   = "replicate-images"
  role   = aws_iam_role.replication.id
  policy = data.aws_iam_policy_document.replication.json
}

# ---------------------------------------------------------------- replication rule
resource "aws_s3_bucket_replication_configuration" "dr" {
  role   = aws_iam_role.replication.arn
  bucket = aws_s3_bucket.source.id

  rule {
    id       = "images-to-${var.dr_region}"
    status   = "Enabled"
    priority = 1

    filter {} # whole bucket; use prefix = "images/" to narrow

    delete_marker_replication {
      status = "Enabled" # soft deletes follow; permanent (versioned) deletes never replicate
    }

    destination {
      bucket        = aws_s3_bucket.replica.arn
      storage_class = var.replica_storage_class

      dynamic "replication_time" {
        for_each = var.enable_rtc ? [1] : []
        content {
          status = "Enabled"
          time {
            minutes = 15
          }
        }
      }

      dynamic "metrics" {
        for_each = var.enable_rtc ? [1] : []
        content {
          status = "Enabled"
          event_threshold {
            minutes = 15
          }
        }
      }
    }
  }

  # Both buckets must be versioned before the rule is created.
  depends_on = [aws_s3_bucket_versioning.source, aws_s3_bucket_versioning.replica]
}

# ---------------------------------------------------------------- optional Object Lock vault
resource "aws_s3_bucket" "backup_vault" {
  count               = var.create_backup_vault ? 1 : 0
  bucket              = "${var.project}-${var.environment}-backup-vault-${local.account_id}-${var.region}"
  object_lock_enabled = true # also turns on versioning
  force_destroy       = var.force_destroy
}

resource "aws_s3_bucket_public_access_block" "backup_vault" {
  count                   = var.create_backup_vault ? 1 : 0
  bucket                  = aws_s3_bucket.backup_vault[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_object_lock_configuration" "backup_vault" {
  count  = var.create_backup_vault ? 1 : 0
  bucket = aws_s3_bucket.backup_vault[0].id

  rule {
    default_retention {
      mode = var.object_lock_mode
      days = var.object_lock_days
    }
  }
}
