output "web_acl_arn" {
  description = "For CloudFront: set this as web_acl_id on the distribution"
  value       = aws_wafv2_web_acl.edge.arn
}

output "web_acl_capacity" {
  description = "WCU used. Until 31 Jan 2027, stay at or under 1,500 to pay the basic $0.60 per million requests"
  value       = aws_wafv2_web_acl.edge.capacity
}

output "log_group" {
  description = "WAF log group (us-east-1 for CLOUDFRONT scope)"
  value       = aws_cloudwatch_log_group.waf.name
}

output "alerts_topic_arn" {
  description = "SNS topic for WAF alarms"
  value       = aws_sns_topic.waf_alerts.arn
}
