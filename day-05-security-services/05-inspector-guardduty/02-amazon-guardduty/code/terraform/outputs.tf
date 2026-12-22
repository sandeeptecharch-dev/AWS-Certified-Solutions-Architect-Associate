output "detector_id" {
  description = "GuardDuty detector ID (needed by most CLI commands)"
  value       = aws_guardduty_detector.this.id
}

output "findings_bucket" {
  description = "Bucket with exported findings"
  value       = aws_s3_bucket.findings.id
}

output "alert_topic_arn" {
  description = "SNS topic for High and Critical findings"
  value       = aws_sns_topic.alerts.arn
}

output "responder_function" {
  description = "Lambda function that isolates hacked instances"
  value       = aws_lambda_function.responder.function_name
}

output "quarantine_security_groups" {
  description = "VPC ID => quarantine security group ID"
  value       = { for vpc, sg in aws_security_group.quarantine : vpc => sg.id }
}
