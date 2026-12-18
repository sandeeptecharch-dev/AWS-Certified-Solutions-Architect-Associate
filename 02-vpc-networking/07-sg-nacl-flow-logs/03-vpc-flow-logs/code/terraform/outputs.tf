output "vpc_id" {
  description = "VPC being logged."
  value       = local.vpc_id
}

output "flow_log_ids" {
  description = "Flow log IDs (check DeliverLogsStatus = SUCCESS with describe-flow-logs)."
  value       = { all_to_s3 = aws_flow_log.all_to_s3.id, rejects_to_cwl = aws_flow_log.rejects_to_cwl.id }
}

output "s3_location" {
  description = "Where the Parquet files land (use it in the Athena table, see code/cli/queries.md)."
  value       = "s3://${aws_s3_bucket.flow_logs.bucket}/${var.environment}/AWSLogs/aws-account-id=${local.account_id}/aws-service=vpcflowlogs/aws-region=${var.region}/"
}

output "reject_log_group" {
  description = "CloudWatch Logs group with REJECT records (Logs Insights)."
  value       = aws_cloudwatch_log_group.rejects.name
}

output "log_format" {
  description = "Custom record format (field order for parsers and queries)."
  value       = local.log_format
}
