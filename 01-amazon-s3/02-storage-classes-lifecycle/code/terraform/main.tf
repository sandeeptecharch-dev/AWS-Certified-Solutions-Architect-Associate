# ShopFast data bucket with storage-class rules:
#   logs/      Standard → Standard-IA (30 d) → Glacier IR (90 d) → Deep Archive (180 d) → delete (7 y)
#   invoices/  Standard → Standard-IA (30 d) → Glacier IR (365 d), never deleted by lifecycle
#   images/    uploaded as INTELLIGENT_TIERING by the app; keep 3 old versions for 30 days
# 💰 Rules are free. Transitions: $0.01-0.07 per 1,000 objects (Mumbai).

data "aws_caller_identity" "current" {}

locals {
  bucket_name = "${var.project}-${var.environment}-data-${data.aws_caller_identity.current.account_id}-${var.region}"
}

resource "aws_s3_bucket" "data" {
  bucket        = local.bucket_name
  force_destroy = var.force_destroy
}

resource "aws_s3_bucket_ownership_controls" "data" {
  bucket = aws_s3_bucket.data.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "data" {
  bucket                  = aws_s3_bucket.data.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "data" {
  bucket = aws_s3_bucket.data.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "data" {
  bucket = aws_s3_bucket.data.id

  # Objects smaller than 128 KB are NOT transitioned (they would cost more in IA / Glacier IR).
  transition_default_minimum_object_size = "all_storage_classes_128K"

  rule {
    id     = "logs-waterfall"
    status = "Enabled"
    filter {
      prefix = "logs/"
    }
    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }
    transition {
      days          = 90
      storage_class = "GLACIER_IR"
    }
    transition {
      days          = 180
      storage_class = "DEEP_ARCHIVE"
    }
    expiration {
      days = var.log_retention_days
    }
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }

  rule {
    id     = "invoices-tiering"
    status = "Enabled"
    filter {
      prefix = "invoices/"
    }
    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }
    transition {
      days          = 365
      storage_class = "GLACIER_IR" # still millisecond access for customer disputes
    }
  }

  rule {
    id     = "images-noncurrent"
    status = "Enabled"
    filter {
      prefix = "images/"
    }
    noncurrent_version_expiration {
      noncurrent_days           = 30
      newer_noncurrent_versions = var.noncurrent_versions_to_keep
    }
  }

  rule {
    id     = "abort-mpu-and-markers"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
    expiration {
      expired_object_delete_marker = true
    }
  }

  depends_on = [aws_s3_bucket_versioning.data]
}

# Optional archive tiers for raw image uploads that only batch jobs read.
# Default Intelligent-Tiering (frequent / infrequent / archive instant) needs no configuration.
resource "aws_s3_bucket_intelligent_tiering_configuration" "raw_images" {
  count  = var.enable_it_archive_tiers ? 1 : 0
  bucket = aws_s3_bucket.data.id
  name   = "raw-images-archive"
  status = "Enabled"

  filter {
    prefix = "images/raw/"
  }
  tiering {
    access_tier = "ARCHIVE_ACCESS"
    days        = 90
  }
  tiering {
    access_tier = "DEEP_ARCHIVE_ACCESS"
    days        = 180
  }
}

# Storage Class Analysis: after ~30 days it tells you when invoices/ become infrequently read.
resource "aws_s3_bucket_analytics_configuration" "invoices" {
  bucket = aws_s3_bucket.data.id
  name   = "invoices-access-pattern"
  filter {
    prefix = "invoices/"
  }
}
