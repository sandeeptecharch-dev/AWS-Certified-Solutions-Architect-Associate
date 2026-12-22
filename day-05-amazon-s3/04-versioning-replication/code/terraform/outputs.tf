output "source_bucket" {
  value = aws_s3_bucket.source.bucket
}

output "replica_bucket" {
  value = aws_s3_bucket.replica.bucket
}

output "replication_role_arn" {
  value = aws_iam_role.replication.arn
}

output "backup_vault" {
  value = var.create_backup_vault ? "${aws_s3_bucket.backup_vault[0].bucket} (${var.object_lock_mode}, ${var.object_lock_days} days)" : null
}

output "next_step" {
  value = "Existing objects are NOT replicated. Run S3 Batch Replication once if the source already has data."
}
