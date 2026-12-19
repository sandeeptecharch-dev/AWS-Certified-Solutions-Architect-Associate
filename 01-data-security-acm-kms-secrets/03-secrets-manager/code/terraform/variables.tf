# Inputs for the ShopFast orders DB secret.

variable "region" {
  description = "AWS Region"
  type        = string
  default     = "ap-south-1"
}

variable "project" {
  description = "Project tag"
  type        = string
  default     = "shopfast"
}

variable "environment" {
  description = "Environment tag and secret path prefix (prod, staging, dev, lab)"
  type        = string
  default     = "lab"
}

variable "owner" {
  description = "Owner tag"
  type        = string
  default     = "platform-team"
}

variable "cost_center" {
  description = "CostCenter tag"
  type        = string
  default     = "cc-1001"
}

variable "service" {
  description = "Service that owns the secret (part of the secret name)"
  type        = string
  default     = "orders"
}

variable "kms_key_arn" {
  description = "Existing customer managed key (e.g. from 11.1.2). Null = create a dedicated key"
  type        = string
  default     = null
}

variable "db_username" {
  description = "Database user stored in the secret"
  type        = string
  default     = "orders_app"
}

variable "db_host" {
  description = "Database endpoint stored in the secret"
  type        = string
  default     = "shopfast-orders.cluster-abcdefghijkl.ap-south-1.rds.amazonaws.com"
}

variable "secret_version" {
  description = "Bump this number to make Terraform write a NEW generated password (write-only values are not diffed)"
  type        = number
  default     = 1
}

variable "reader_role_name" {
  description = "Name of the IAM role that may read the secret (the ECS task execution role)"
  type        = string
  default     = "shopfast-orders-api-exec"
}

variable "recovery_window_in_days" {
  description = "Days a deleted secret can still be restored (7-30; 0 = delete immediately, lab only)"
  type        = number
  default     = 7
}

variable "replica_region" {
  description = "Optional DR Region for a replica secret (e.g. ap-southeast-1). Each replica costs $0.40/month"
  type        = string
  default     = null
}

variable "replica_kms_key_arn" {
  description = "KMS key in the replica Region (null = aws/secretsmanager there)"
  type        = string
  default     = null
}
