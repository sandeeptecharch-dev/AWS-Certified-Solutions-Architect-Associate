# Inputs for the ShopFast audit trail (CloudTrail -> S3 + CloudWatch Logs + alarms).

variable "region" {
  description = "AWS Region (home Region of the trail)"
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
  default     = "security-team"
}

variable "cost_center" {
  description = "CostCenter tag"
  type        = string
  default     = "cc-1001"
}

variable "trail_name" {
  description = "Trail name"
  type        = string
  default     = "shopfast-audit"
}

variable "is_organization_trail" {
  description = "Log every account in the AWS Organization (run from the management account or a delegated admin)"
  type        = bool
  default     = false
}

variable "organization_id" {
  description = "Organization ID (o-xxxxxxxxxx). Required when is_organization_trail = true (bucket policy path)."
  type        = string
  default     = ""
}

variable "create_kms_key" {
  description = "Encrypt log files with a dedicated customer managed key (recommended in prod, 💰 $1/month)"
  type        = bool
  default     = true
}

variable "log_retention_days" {
  description = "Delete log files from S3 after this many days (7 years = 2557 for many audits)"
  type        = number
  default     = 2557
}

variable "glacier_after_days" {
  description = "Move log files to S3 Glacier Instant Retrieval after this many days"
  type        = number
  default     = 90
}

variable "enable_object_lock" {
  description = "WORM protection: nobody (not even admins) can delete logs during the lock period. Can only be set at bucket creation."
  type        = bool
  default     = false
}

variable "object_lock_days" {
  description = "Object Lock retention in GOVERNANCE mode"
  type        = number
  default     = 365
}

variable "cloudwatch_retention_days" {
  description = "How long the searchable copy stays in CloudWatch Logs"
  type        = number
  default     = 90
}

variable "data_event_bucket_arns" {
  description = "S3 bucket ARNs whose object WRITES and DELETES are logged as data events (💰 $0.10 per 100,000 events)"
  type        = list(string)
  default     = []
}

variable "enable_insights" {
  description = "CloudTrail Insights on management events (unusual API call and error rates). 💰 $0.35 per 100,000 events analysed, per insight type."
  type        = bool
  default     = false
}

variable "alert_email" {
  description = "Email that receives security alarms (confirm the subscription email). Empty = no subscription."
  type        = string
  default     = ""
}
