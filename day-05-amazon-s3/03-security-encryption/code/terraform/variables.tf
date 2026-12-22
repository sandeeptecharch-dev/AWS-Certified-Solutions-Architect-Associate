# Inputs for the ShopFast invoices bucket (SSE-KMS, strict bucket policy, finance access point).

variable "kms_key_arn" {
  description = "Customer managed KMS key ARN (e.g. alias/shopfast-data from lesson 11.1). Its key policy must allow the roles below."
  type        = string
}

variable "writer_role_arns" {
  description = "Roles that may WRITE invoices, e.g. the orders-api ECS task role"
  type        = list(string)
}

variable "reader_role_arns" {
  description = "Roles that may READ invoices directly, e.g. the invoice-download Lambda role"
  type        = list(string)
  default     = []
}

variable "finance_role_arns" {
  description = "Finance team roles that read invoices/ through the finance access point"
  type        = list(string)
  default     = []
}

variable "admin_role_arns" {
  description = "Break-glass/platform roles that keep full access (so a bad policy can't lock everyone out)"
  type        = list(string)
}

variable "force_destroy" {
  description = "Allow terraform destroy to delete a non-empty bucket. true only for labs."
  type        = bool
  default     = false
}
