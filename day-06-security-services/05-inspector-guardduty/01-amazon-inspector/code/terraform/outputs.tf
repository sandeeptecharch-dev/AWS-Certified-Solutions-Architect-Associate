output "scan_types" {
  description = "Resource types Inspector scans in this account and Region"
  value       = aws_inspector2_enabler.this.resource_types
}

output "alert_topic_arn" {
  description = "SNS topic that receives urgent findings"
  value       = aws_sns_topic.alerts.arn
}

output "event_rule_name" {
  description = "EventBridge rule: critical + exploit known + fix available"
  value       = aws_cloudwatch_event_rule.urgent.name
}
