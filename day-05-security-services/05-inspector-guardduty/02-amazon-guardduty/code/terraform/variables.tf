# Inputs for the ShopFast Amazon GuardDuty setup.

variable "region" {
  description = "AWS Region (this service is Regional: apply once per Region you use)"
  type        = string
  default     = "ap-south-1"
}

variable "project" {
  description = "Project tag"
  type        = string
  default     = "shopfast-lab115"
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

variable "alert_email" {
  description = "Email for alerts. Empty = topic without a subscription."
  type        = string
  default     = ""
}

variable "protection_plans" {
  description = "GuardDuty protection plans to switch on. Each one is billed separately after its 30-day trial."
  type        = set(string)
  default     = ["S3_DATA_EVENTS", "EBS_MALWARE_PROTECTION"]

  validation {
    condition = alltrue([
      for p in var.protection_plans : contains([
        "S3_DATA_EVENTS", "EKS_AUDIT_LOGS", "EBS_MALWARE_PROTECTION", "RDS_LOGIN_EVENTS", "LAMBDA_NETWORK_LOGS",
      ], p)
    ])
    error_message = "Runtime Monitoring has its own variable (runtime_monitoring); see the AWS docs for newer plans."
  }
}

variable "runtime_monitoring" {
  description = "Runtime Monitoring agent on EC2, ECS on Fargate and EKS (💰 from $1.81 per vCPU per month in Mumbai)"
  type        = bool
  default     = false
}

variable "alert_min_severity" {
  description = "Alert on findings with this severity or higher (7 = High, 9 = Critical)"
  type        = number
  default     = 7

  validation {
    condition     = var.alert_min_severity >= 1 && var.alert_min_severity <= 10
    error_message = "GuardDuty severity runs from 1.0 to 10.0."
  }
}

variable "responder_dry_run" {
  description = "true = the responder only logs what it would do. Set false after you have watched it for a few weeks."
  type        = bool
  default     = true
}

variable "quarantine_vpc_ids" {
  description = "VPCs that get an empty quarantine security group for the responder. Empty = responder can only log."
  type        = set(string)
  default     = []
}

variable "findings_retention_days" {
  description = "How long exported findings stay in S3 (GuardDuty itself keeps them for 90 days)"
  type        = number
  default     = 365
}

variable "force_destroy_bucket" {
  description = "Allow terraform destroy to delete a non-empty findings bucket. Labs only."
  type        = bool
  default     = false
}
