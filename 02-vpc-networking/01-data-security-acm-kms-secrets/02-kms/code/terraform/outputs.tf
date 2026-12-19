output "key_arn" {
  description = "Pass to RDS (kms_key_id), Secrets Manager, EBS default key, etc."
  value       = aws_kms_key.data.arn
}

output "key_alias" {
  value = aws_kms_alias.data.name
}

output "rotation" {
  value = "every ${var.rotation_period_in_days} days, deletion window ${var.deletion_window_in_days} days"
}

output "invoices_bucket" {
  value = var.create_invoices_bucket ? aws_s3_bucket.invoices[0].bucket : null
}
