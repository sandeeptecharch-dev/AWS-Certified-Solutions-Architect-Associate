output "secret_arn" {
  description = "Use in the ECS task definition: secrets[].valueFrom = \"<arn>:password::\""
  value       = aws_secretsmanager_secret.db.arn
}

output "secret_name" {
  value = aws_secretsmanager_secret.db.name
}

output "reader_role_arn" {
  description = "Set as executionRoleArn in the orders-api task definition"
  value       = aws_iam_role.reader.arn
}

output "kms_key_arn" {
  value = local.kms_key_arn
}

output "ecs_secrets_snippet" {
  description = "Paste into the container definition"
  value = jsonencode([
    { name = "DB_USERNAME", valueFrom = "${aws_secretsmanager_secret.db.arn}:username::" },
    { name = "DB_PASSWORD", valueFrom = "${aws_secretsmanager_secret.db.arn}:password::" },
  ])
}
