# Inputs for the ShopFast website: private S3 + CloudFront + OAC.

variable "domain_aliases" {
  description = "Custom domains, e.g. [\"shopfast.com\", \"www.shopfast.com\"]. Empty = use the *.cloudfront.net name."
  type        = list(string)
  default     = []
}

variable "acm_certificate_arn" {
  description = "ACM certificate ARN in us-east-1 covering domain_aliases (lesson 11.1). Required if domain_aliases is set."
  type        = string
  default     = ""

  validation {
    condition     = var.acm_certificate_arn == "" || can(regex("^arn:aws:acm:us-east-1:", var.acm_certificate_arn))
    error_message = "CloudFront only accepts ACM certificates from us-east-1."
  }
}

variable "price_class" {
  description = "PriceClass_100 (NA/EU), PriceClass_200 (+Asia incl. India, Middle East, Africa), PriceClass_All"
  type        = string
  default     = "PriceClass_200"
}

variable "web_acl_arn" {
  description = "Optional WAFv2 web ACL ARN (scope CLOUDFRONT, us-east-1), see Module 11.2"
  type        = string
  default     = ""
}

variable "logs_bucket_domain" {
  description = "Optional logs bucket domain (e.g. shopfast-prod-logs-<acct>-ap-south-1.s3.amazonaws.com) for standard logs"
  type        = string
  default     = ""
}

variable "force_destroy" {
  description = "Allow terraform destroy to delete the non-empty site bucket. true only for labs."
  type        = bool
  default     = false
}
