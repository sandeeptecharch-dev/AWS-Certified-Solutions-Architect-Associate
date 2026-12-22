# Inputs for the ShopFast Amazon Inspector setup.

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

variable "scan_types" {
  description = "What Inspector scans. LAMBDA_CODE and CODE_REPOSITORY are not offered in ap-south-1 (checked Dec 2026)."
  type        = set(string)
  default     = ["ECR", "LAMBDA"] # lab default; prod adds EC2

  validation {
    condition = length(var.scan_types) > 0 && alltrue([
      for t in var.scan_types : contains(["EC2", "ECR", "LAMBDA", "LAMBDA_CODE", "CODE_REPOSITORY"], t)
    ])
    error_message = "Use one or more of EC2, ECR, LAMBDA, LAMBDA_CODE, CODE_REPOSITORY."
  }

  validation {
    condition     = !contains(var.scan_types, "LAMBDA_CODE") || contains(var.scan_types, "LAMBDA")
    error_message = "LAMBDA_CODE needs LAMBDA (standard scanning) as well."
  }
}

variable "manage_ecr_scanning" {
  description = "Set the ECR registry to ENHANCED scanning. This REPLACES the registry-wide scanning rules of the account."
  type        = bool
  default     = true
}

variable "continuous_repositories" {
  description = "ECR repository patterns re-scanned whenever a new CVE appears (production images)"
  type        = list(string)
  default     = ["shopfast/prod/*"]
}

variable "on_push_repositories" {
  description = "ECR repository patterns scanned once, at push (cheaper: no re-scan charges)"
  type        = list(string)
  default     = ["shopfast/dev/*"]
}

variable "accepted_vulnerabilities" {
  description = "CVE ID => reason. Risk accepted by a human, hidden by a suppression rule. Review every quarter."
  type        = map(string)
  default     = {}
}
