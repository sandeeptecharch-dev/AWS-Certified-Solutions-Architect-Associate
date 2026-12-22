# Inputs for the ShopFast DDoS-resilient edge: origin lock (free) + optional Shield Advanced protections.

variable "region" {
  description = "Home Region of the workload"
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

variable "alb_security_group_id" {
  description = "Security group of the internet-facing ALB behind CloudFront. Remove any 0.0.0.0/0 rule from it yourself."
  type        = string
}

variable "alb_https_listener_arn" {
  description = "HTTPS listener of that ALB. Its DEFAULT action must be a fixed 403 response."
  type        = string
}

variable "target_group_arn" {
  description = "Target group of the application"
  type        = string
}

variable "alb_arn_suffix" {
  description = "ALB ARN suffix for CloudWatch, for example app/shopfast-prod-api/0123456789abcdef"
  type        = string
}

variable "origin_verify_values" {
  description = "Secret values CloudFront sends in X-Origin-Verify. Two values during a rotation, one otherwise. Create with: openssl rand -hex 24"
  type        = list(string)
  sensitive   = true
  validation {
    condition     = length(var.origin_verify_values) >= 1 && length(var.origin_verify_values) <= 2 && alltrue([for v in var.origin_verify_values : length(v) >= 32])
    error_message = "Give 1 or 2 values with at least 32 characters each."
  }
}

variable "requests_per_target_alarm" {
  description = "Alarm when one target gets more than this many requests per minute"
  type        = number
  default     = 6000
}

variable "alert_email" {
  description = "Email for alarms. Empty = no subscription."
  type        = string
  default     = ""
}

variable "shield_advanced_resources" {
  description = <<-EOT
    name => ARN of resources to protect with Shield Advanced (CloudFront distribution, ALB, Elastic IP, hosted zone).
    💰 Works only if your organization ALREADY has the subscription ($3,000/month, 1-year commitment).
    This code never creates the subscription. Leave empty to use only the free Shield Standard.
  EOT
  type        = map(string)
  default     = {}
}

variable "shield_emergency_contacts" {
  description = "People the Shield Response Team calls (proactive engagement). Phone in +<country><number> format."
  type = list(object({
    email = string
    phone = string
    notes = optional(string, "ShopFast on-call")
  }))
  default = []
}
