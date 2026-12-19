output "regional_certificate_arn" {
  description = "Use on the ALB HTTPS listener (same Region)"
  value       = aws_acm_certificate_validation.regional.certificate_arn
}

output "cloudfront_certificate_arn" {
  description = "Use in the CloudFront distribution viewer_certificate (us-east-1)"
  value       = var.create_cloudfront_certificate ? aws_acm_certificate_validation.cloudfront[0].certificate_arn : null
}

output "validation_records" {
  description = "Keep these CNAMEs forever: ACM re-checks them at every renewal"
  value       = { for k, r in aws_route53_record.regional_validation : k => r.records }
}

output "https_listener_arn" {
  value = local.create_listeners ? aws_lb_listener.https[0].arn : null
}

output "alert_topic_arn" {
  value = aws_sns_topic.cert_alerts.arn
}
