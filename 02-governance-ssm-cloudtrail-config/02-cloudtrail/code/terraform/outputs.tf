output "trail_arn" {
  value = aws_cloudtrail.audit.arn
}

output "log_bucket" {
  description = "Log files land under s3://<bucket>/AWSLogs/<account>/CloudTrail/<region>/YYYY/MM/DD/"
  value       = aws_s3_bucket.trail.bucket
}

output "log_group" {
  description = "Searchable copy for CloudWatch Logs Insights"
  value       = aws_cloudwatch_log_group.trail.name
}

output "kms_key_arn" {
  value = var.create_kms_key ? aws_kms_key.trail[0].arn : null
}

output "security_alerts_topic" {
  value = aws_sns_topic.security_alerts.arn
}

output "alarms" {
  value = [for a in aws_cloudwatch_metric_alarm.security : a.alarm_name]
}
