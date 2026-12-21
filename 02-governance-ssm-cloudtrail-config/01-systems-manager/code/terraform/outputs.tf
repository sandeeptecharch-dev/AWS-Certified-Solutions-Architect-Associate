output "instance_profile" {
  description = "Attach to EC2 launch templates so instances become managed nodes"
  value       = aws_iam_instance_profile.ssm_instance.name
}

output "parameter_path" {
  description = "Where orders-api reads its settings (GetParametersByPath)"
  value       = local.param_path
}

output "session_log_group" {
  value = aws_cloudwatch_log_group.sessions.name
}

output "patch_baseline_id" {
  value = aws_ssm_patch_baseline.al2023.id
}

output "maintenance_window_id" {
  value = aws_ssm_maintenance_window.patching.id
}

output "lab_instance_id" {
  description = "Connect with: aws ssm start-session --target <id>"
  value       = var.create_lab_instance ? aws_instance.lab[0].id : null
}
