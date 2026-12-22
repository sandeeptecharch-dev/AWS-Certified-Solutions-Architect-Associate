# Inputs for ShopFast's findings hub (Security Hub CSPM) and investigation graph (Detective).

variable "region" {
  description = "Home Region. Security Hub and Detective are Regional; findings from other Regions can be aggregated here."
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

variable "standards" {
  description = "CSPM standards to turn on. 💰 Every check costs $0.001 after the 30-day trial, and AWS Config must be recording."
  type        = map(string)
  default = {
    fsbp = "aws-foundational-security-best-practices/v/1.0.0"
    # cis5 = "cis-aws-foundations-benchmark/v/5.0.0"
  }
}

variable "aggregate_regions" {
  description = "Other Regions whose findings are copied into the home Region. Empty = no aggregator."
  type        = list(string)
  default     = []
}

variable "critical_apps" {
  description = "Values of the App tag whose HIGH findings are raised to CRITICAL"
  type        = list(string)
  default     = ["payments", "orders-api"]
}

variable "enable_detective" {
  description = "Create the Detective behavior graph. 💰 $2.50 per GB analyzed in Mumbai after the 30-day trial."
  type        = bool
  default     = false
}

variable "enable_essentials" {
  description = "Turn on the paid Security Hub Essentials plan (exposure findings, attack paths). 💰 about $4.16 per EC2 instance per month in Mumbai after the 30-day trial."
  type        = bool
  default     = false
}

variable "alert_email" {
  description = "Email for urgent findings. Empty = no subscription."
  type        = string
  default     = ""
}
