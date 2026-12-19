# Inputs for the ShopFast data key + encrypted invoices bucket.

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
  description = "Environment tag (prod, staging, dev, lab)"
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

variable "key_alias" {
  description = "Alias without the alias/ prefix"
  type        = string
  default     = "shopfast-data"
}

variable "key_admin_role_arns" {
  description = "Roles that MANAGE the key (rotate, tag, schedule deletion) but cannot decrypt"
  type        = list(string)
}

variable "key_user_role_arns" {
  description = "Roles that USE the key (encrypt/decrypt) through the allowed AWS services, e.g. the orders-api ECS task role"
  type        = list(string)
}

variable "via_services" {
  description = "Service prefixes key users may go through (kms:ViaService)"
  type        = list(string)
  default     = ["s3", "rds", "secretsmanager", "dynamodb"]
}

variable "rotation_period_in_days" {
  description = "Automatic rotation period (90-2560 days)"
  type        = number
  default     = 365

  validation {
    condition     = var.rotation_period_in_days >= 90 && var.rotation_period_in_days <= 2560
    error_message = "rotation_period_in_days must be between 90 and 2560."
  }
}

variable "deletion_window_in_days" {
  description = "Waiting period before a scheduled deletion becomes final (7-30). Keep 30 in prod."
  type        = number
  default     = 30

  validation {
    condition     = var.deletion_window_in_days >= 7 && var.deletion_window_in_days <= 30
    error_message = "deletion_window_in_days must be between 7 and 30."
  }
}

variable "multi_region" {
  description = "Create a multi-Region primary key (mrk-...). Each replica costs another $1/month."
  type        = bool
  default     = false
}

variable "create_invoices_bucket" {
  description = "Create an S3 bucket encrypted with this key (SSE-KMS + Bucket Key)"
  type        = bool
  default     = true
}
