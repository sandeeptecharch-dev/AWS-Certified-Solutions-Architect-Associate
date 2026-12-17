output "vpc_id" {
  value = aws_vpc.this.id
}

output "gateway_endpoints" {
  description = "Gateway endpoint IDs and the prefix list each adds to the route tables"
  value = { for k, e in aws_vpc_endpoint.gateway : k => {
    id             = e.id
    prefix_list_id = e.prefix_list_id
  } }
}

output "interface_endpoints" {
  description = "Interface endpoint IDs and their first DNS name"
  value       = { for k, e in aws_vpc_endpoint.interface : k => { id = e.id, dns = try(e.dns_entry[0].dns_name, null) } }
}

output "interface_endpoint_monthly_cost_usd" {
  description = "Hourly part only, ap-south-1 list price (~$0.013/hour per endpoint per AZ). Data is extra (~$0.01/GB)."
  value       = format("%.2f", length(var.interface_services) * var.endpoint_az_count * 0.013 * 730)
}

output "buckets" {
  value = { receipts = local.receipts_bucket, blocked = local.blocked_bucket }
}

output "test_instance_id" {
  value = try(aws_instance.test[0].id, null)
}

output "lab3_test_command" {
  description = "Paste into your terminal: runs the Lab 3 checks on the private test instance via SSM Run Command"
  value = var.create_test_instance ? join(" ", [
    "aws ssm send-command --region ${var.region} --instance-ids ${aws_instance.test[0].id}",
    "--document-name AWS-RunShellScript --query Command.CommandId --output text",
    "--parameters '{\"commands\":[",
    "\"getent hosts logs.${var.region}.amazonaws.com\",",
    "\"aws s3 cp s3://${local.receipts_bucket}/hello.txt - --region ${var.region}\",",
    "\"aws s3 cp s3://${local.blocked_bucket}/hello.txt - --region ${var.region} || echo BLOCKED-by-endpoint-policy\",",
    "\"aws logs create-log-stream --region ${var.region} --log-group-name ${local.log_group_name} --log-stream-name lab28-$(date +%s) && echo LOGS-OK\",",
    "\"curl -s -m 5 https://checkip.amazonaws.com || echo NO-INTERNET\"]}'",
  ]) : null
}
