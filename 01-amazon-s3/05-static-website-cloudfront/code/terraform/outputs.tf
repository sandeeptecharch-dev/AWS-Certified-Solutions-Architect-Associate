output "site_bucket" {
  value = aws_s3_bucket.site.bucket
}

output "distribution_id" {
  description = "Use with: aws cloudfront create-invalidation --distribution-id <id> --paths /index.html"
  value       = aws_cloudfront_distribution.site.id
}

output "url" {
  value = "https://${aws_cloudfront_distribution.site.domain_name}"
}

output "route53_alias_target" {
  description = "For a Route 53 alias record (lesson 2.10): name + this hosted zone ID"
  value = {
    name    = aws_cloudfront_distribution.site.domain_name
    zone_id = aws_cloudfront_distribution.site.hosted_zone_id
  }
}
