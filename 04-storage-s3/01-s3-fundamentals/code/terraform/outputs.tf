output "bucket_name" {
  description = "Use in app config, IAM policies and later lessons"
  value       = aws_s3_bucket.this.bucket
}

output "bucket_arn" {
  value = aws_s3_bucket.this.arn
}

output "bucket_regional_domain_name" {
  description = "REST endpoint, e.g. for a CloudFront origin (lesson 4.1.5)"
  value       = aws_s3_bucket.this.bucket_regional_domain_name
}

output "encryption" {
  value = local.use_kms ? "SSE-KMS + Bucket Key" : "SSE-S3 (AES256)"
}
