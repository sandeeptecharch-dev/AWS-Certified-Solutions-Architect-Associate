output "config_bucket" {
  value = aws_s3_bucket.config.bucket
}

output "recorder" {
  value = aws_config_configuration_recorder.this.name
}

output "rules" {
  description = "Rule names (check with: aws configservice describe-compliance-by-config-rule)"
  value       = [for r in aws_config_config_rule.managed : r.name]
}

output "remediation_role_arn" {
  value = var.auto_remediate_ssh ? aws_iam_role.remediation[0].arn : null
}

output "compliance_topic_arn" {
  value = aws_sns_topic.compliance.arn
}
