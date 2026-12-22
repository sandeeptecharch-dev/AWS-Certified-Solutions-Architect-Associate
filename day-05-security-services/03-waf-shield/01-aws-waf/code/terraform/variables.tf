# Inputs for the ShopFast web ACL (CloudFront or Regional).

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

variable "scope" {
  description = "CLOUDFRONT (for distributions, created in us-east-1) or REGIONAL (ALB, API Gateway, Cognito, ...)"
  type        = string
  default     = "CLOUDFRONT"
  validation {
    condition     = contains(["CLOUDFRONT", "REGIONAL"], var.scope)
    error_message = "scope must be CLOUDFRONT or REGIONAL."
  }
}

variable "resource_arns" {
  description = "REGIONAL only: name => ARN of the ALBs / API stages to protect. CloudFront uses web_acl_id on the distribution instead."
  type        = map(string)
  default     = {}
  validation {
    condition     = var.scope == "REGIONAL" || length(var.resource_arns) == 0
    error_message = "resource_arns works only with scope = REGIONAL. For CloudFront, set web_acl_id on the distribution."
  }
}

variable "enforce" {
  description = "false = managed rule groups only COUNT (start here), true = they BLOCK. Go to true after reading the logs for 1-2 weeks."
  type        = bool
  default     = false
}

variable "enable_anti_ddos" {
  description = "Anti-DDoS managed rule group. 💰 Until 31 Jan 2027: $20/month + $0.15 per million requests. Included from 1 Feb 2027 and with Shield Advanced."
  type        = bool
  default     = false
}

variable "enable_bot_control" {
  description = "Bot Control, COMMON level, on the search pages only. 💰 Until 31 Jan 2027: $10/month + $1 per million after 10 million free. Included from 1 Feb 2027."
  type        = bool
  default     = false
}

variable "rate_limit_per_ip" {
  description = "Max requests per IP in 5 minutes for the whole site. Mobile networks put many real users behind one IP: measure first."
  type        = number
  default     = 2000
}

variable "login_rate_limit_per_ip" {
  description = "Max POST requests per IP in 5 minutes to the login path"
  type        = number
  default     = 100
}

variable "login_path" {
  description = "Login path protected by the strict rate limit"
  type        = string
  default     = "/api/login"
}

variable "upload_path" {
  description = "Path that may receive bodies over 8 KB (customer photos)"
  type        = string
  default     = "/api/reviews/photos"
}

variable "blocked_cidrs" {
  description = "IPv4 CIDRs to block at once during an incident, for example [\"203.0.113.0/24\"]"
  type        = list(string)
  default     = []
}

variable "log_retention_days" {
  description = "Retention of the WAF log group"
  type        = number
  default     = 30
}

variable "blocked_requests_alarm" {
  description = "Alarm when this many requests are blocked in 5 minutes"
  type        = number
  default     = 5000
}

variable "alert_email" {
  description = "Email for alarms (confirm the subscription email). Empty = no subscription."
  type        = string
  default     = ""
}
