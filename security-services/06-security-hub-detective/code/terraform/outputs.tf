output "security_hub_arn" {
  value = aws_securityhub_account.this.arn
}

output "standards" {
  description = "Standards that are on"
  value       = [for s in aws_securityhub_standards_subscription.this : s.standards_arn]
}

output "insight_arn" {
  description = "Read it with: aws securityhub get-insight-results --insight-arn <arn>"
  value       = aws_securityhub_insight.worst_resources.arn
}

output "findings_topic_arn" {
  value = aws_sns_topic.findings.arn
}

output "detective_graph_arn" {
  description = "Pass this to code/cli/detective-lab.sh or aws detective start-investigation"
  value       = var.enable_detective ? aws_detective_graph.this[0].graph_arn : null
}
