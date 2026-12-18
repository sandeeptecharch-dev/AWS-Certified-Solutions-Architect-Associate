# ---- Common tags / location -------------------------------------------------------------
variable "region" {
  description = "AWS Region for every resource."
  type        = string
  default     = "ap-south-1"
}

variable "project" {
  description = "Project tag and name prefix."
  type        = string
  default     = "shopfast"
}

variable "environment" {
  description = "Environment tag (prod, staging, dev). Also the S3 prefix for this VPC's logs."
  type        = string
  default     = "prod"
}

variable "owner" {
  description = "Owner tag (team or person)."
  type        = string
  default     = "platform-team"
}

variable "cost_center" {
  description = "CostCenter tag for cost allocation."
  type        = string
  default     = "security"
}

# ---- What to log --------------------------------------------------------------------------
variable "vpc_id" {
  description = "VPC to log. Leave null to create a small, free lab VPC."
  type        = string
  default     = null
}

variable "vpc_cidr" {
  description = "CIDR of the lab VPC (only used when vpc_id is null)."
  type        = string
  default     = "10.0.0.0/16"
}

variable "app_cidrs" {
  description = "App-tier subnets. A REJECT to the DB port from anywhere else raises the alarm."
  type        = list(string)
  default     = ["10.0.16.0/20", "10.0.32.0/20", "10.0.48.0/20"]
}

variable "db_port" {
  description = "Database port watched by the metric filter."
  type        = number
  default     = 5432
}

variable "aggregation_interval" {
  description = "Max aggregation interval in seconds: 60 (more detail, more records) or 600."
  type        = number
  default     = 60

  validation {
    condition     = contains([60, 600], var.aggregation_interval)
    error_message = "aggregation_interval must be 60 or 600."
  }
}

# ---- Retention and alerts -----------------------------------------------------------------
variable "cwl_retention_days" {
  description = "CloudWatch Logs retention for the REJECT stream."
  type        = number
  default     = 30
}

variable "s3_glacier_after_days" {
  description = "Move S3 flow logs to Glacier Instant Retrieval after this many days."
  type        = number
  default     = 30
}

variable "s3_expire_after_days" {
  description = "Delete S3 flow logs after this many days (match your compliance period, e.g. PCI = 365)."
  type        = number
  default     = 365
}

variable "alarm_email" {
  description = "Optional e-mail for the REJECT alarm (confirm the SNS subscription mail). Null = no subscription."
  type        = string
  default     = null
}
