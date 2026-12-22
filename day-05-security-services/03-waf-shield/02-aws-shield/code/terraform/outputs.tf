output "cloudfront_origin_header" {
  description = "Add this header name as a custom origin header on the CloudFront distribution (value: the newest secret)"
  value       = "X-Origin-Verify"
}

output "alerts_topic_arn" {
  description = "SNS topic for the ALB and DDoS alarms"
  value       = aws_sns_topic.ddos_alerts.arn
}

output "shield_protection_ids" {
  description = "Shield Advanced protections (empty without a subscription)"
  value       = { for k, p in aws_shield_protection.this : k => p.id }
}
