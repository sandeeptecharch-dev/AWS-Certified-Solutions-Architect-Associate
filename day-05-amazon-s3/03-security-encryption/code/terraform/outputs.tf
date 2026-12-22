output "bucket_name" {
  value = aws_s3_bucket.invoices.bucket
}

output "finance_access_point_alias" {
  description = "Finance uses this alias like a bucket name: aws s3 ls s3://<alias>/invoices/"
  value       = length(aws_s3_access_point.finance) > 0 ? aws_s3_access_point.finance[0].alias : null
}

output "reminder" {
  value = "The KMS key policy must also allow kms:GenerateDataKey (writers) and kms:Decrypt (readers, finance)."
}
