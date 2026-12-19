# Inputs for the ShopFast ACM module. Defaults are realistic; override in terraform.tfvars.

variable "region" {
  description = "Region of the ALB that will use the certificate"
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
  description = "Owner tag (team or e-mail alias)"
  type        = string
  default     = "platform-team"
}

variable "cost_center" {
  description = "CostCenter tag"
  type        = string
  default     = "cc-1001"
}

variable "hosted_zone_id" {
  description = "Route 53 public hosted zone ID that serves the domain (e.g. Z0123456789ABCDEFGHIJ)"
  type        = string
}

variable "domain_name" {
  description = "Main name on the regional (ALB) certificate"
  type        = string
  default     = "api.shopfast.com"
}

variable "subject_alternative_names" {
  description = "Extra names (SANs) on the regional certificate"
  type        = list(string)
  default     = ["*.shopfast.com"]
}

variable "key_algorithm" {
  description = "RSA_2048 (most compatible) or EC_prime256v1 (smaller, faster TLS handshakes)"
  type        = string
  default     = "EC_prime256v1"

  validation {
    condition     = contains(["RSA_2048", "EC_prime256v1", "EC_secp384r1"], var.key_algorithm)
    error_message = "key_algorithm must be RSA_2048, EC_prime256v1 or EC_secp384r1."
  }
}

variable "create_cloudfront_certificate" {
  description = "Also issue a certificate in us-east-1 for CloudFront"
  type        = bool
  default     = false
}

variable "cloudfront_domain_names" {
  description = "Names for the CloudFront certificate (first one is the main name). Include the apex."
  type        = list(string)
  default     = ["shopfast.com", "www.shopfast.com"]
}

variable "alb_arn" {
  description = "Existing ALB ARN. If set (with target_group_arn), HTTPS:443 and HTTP:80->443 listeners are created"
  type        = string
  default     = null
}

variable "target_group_arn" {
  description = "Target group the HTTPS listener forwards to (e.g. orders-api)"
  type        = string
  default     = null
}

variable "ssl_policy" {
  description = "ALB TLS security policy. TLS 1.3 + 1.2 only."
  type        = string
  default     = "ELBSecurityPolicy-TLS13-1-2-2021-06"
}

variable "alarm_days_to_expiry" {
  description = "Alarm when a certificate has fewer days than this left (ACM renews at 45)"
  type        = number
  default     = 30
}

variable "alarm_email" {
  description = "E-mail subscribed to the expiry alarm topic (confirm the subscription e-mail). Null = no subscription"
  type        = string
  default     = null
}
