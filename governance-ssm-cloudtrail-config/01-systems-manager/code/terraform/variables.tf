# Inputs for the ShopFast Systems Manager baseline (fleet access, config, patching).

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

variable "service_name" {
  description = "Application whose settings live under /<project>/<environment>/<service_name>/"
  type        = string
  default     = "orders-api"
}

variable "kms_key_arn" {
  description = "Customer managed KMS key for SecureString parameters and session logs (11.1 alias/shopfast-data). Empty = AWS managed aws/ssm key for parameters and no session log encryption."
  type        = string
  default     = ""
}

variable "manage_session_preferences" {
  description = "Create the account-wide Session Manager preferences document (SSM-SessionManagerRunShell). Set false if it already exists (import it instead)."
  type        = bool
  default     = true
}

variable "enable_default_host_management" {
  description = "Turn on Default Host Management Configuration (DHMC): every EC2 instance with IMDSv2 becomes managed without an instance profile."
  type        = bool
  default     = false
}

variable "session_log_retention_days" {
  description = "CloudWatch Logs retention for Session Manager transcripts"
  type        = number
  default     = 90
}

variable "session_idle_timeout_minutes" {
  description = "Close an idle Session Manager session after this many minutes (1-60)"
  type        = number
  default     = 20

  validation {
    condition     = var.session_idle_timeout_minutes >= 1 && var.session_idle_timeout_minutes <= 60
    error_message = "session_idle_timeout_minutes must be 1-60."
  }
}

variable "patch_group" {
  description = "Value of the 'Patch Group' tag that links instances to the baseline and the maintenance window"
  type        = string
  default     = "shopfast-al2023"
}

variable "patch_approve_after_days" {
  description = "Auto-approve Security patches this many days after release (gives time to test in staging)"
  type        = number
  default     = 7
}

variable "maintenance_window_cron" {
  description = "When patching runs (in maintenance_window_timezone). Default: Sunday 02:00, lowest ShopFast traffic."
  type        = string
  default     = "cron(0 2 ? * SUN *)"
}

variable "maintenance_window_timezone" {
  description = "IANA time zone for the maintenance window"
  type        = string
  default     = "Asia/Kolkata"
}

variable "create_lab_instance" {
  description = "Create one t3.micro managed instance (no SSH key, no inbound rules). 💰 ~$0.0112/hour outside the free tier."
  type        = bool
  default     = false
}

variable "lab_subnet_id" {
  description = "Subnet for the lab instance. It needs a route to the SSM endpoints: IGW + public IP, NAT, or VPC interface endpoints (ssm, ssmmessages, ec2messages)."
  type        = string
  default     = ""
}

variable "lab_instance_type" {
  description = "Lab instance type"
  type        = string
  default     = "t3.micro"
}
