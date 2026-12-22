output "bucket_name" {
  value = aws_s3_bucket.data.bucket
}

output "lifecycle_rules" {
  value = [for r in aws_s3_bucket_lifecycle_configuration.data.rule : r.id]
}

output "upload_hint" {
  description = "How the app should upload images so they land in Intelligent-Tiering"
  value       = "aws s3 cp <file> s3://${aws_s3_bucket.data.bucket}/images/<id>/<name> --storage-class INTELLIGENT_TIERING"
}
