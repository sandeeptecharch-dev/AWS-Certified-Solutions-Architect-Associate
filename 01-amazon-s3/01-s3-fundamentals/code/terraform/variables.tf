# Inputs for the ShopFast baseline bucket.

variable "bucket_purpose" {
  description = "Short purpose used in the bucket name, e.g. images, invoices, logs"
  type        = string
  default     = "images"

  validation {
    condition     = can(regex("^[a-z0-9-]{3,20}$", var.bucket_purpose))
    error_message = "bucket_purpose: 3-20 lowercase letters, digits or hyphens."
  }
}

variable "kms_key_arn" {
  description = "Customer managed KMS key ARN for SSE-KMS (from lesson 11.1). Empty = SSE-S3 (free, AWS managed)."
  type        = string
  default     = ""
}

variable "versioning" {
  description = "Turn on versioning (recommended for every prod bucket; see 4.1.4)"
  type        = bool
  default     = true
}

variable "abort_incomplete_mpu_days" {
  description = "Delete parts of unfinished multipart uploads after N days (you pay for them otherwise)"
  type        = number
  default     = 7
}

variable "force_destroy" {
  description = "Allow terraform destroy to delete a non-empty bucket. true only for labs."
  type        = bool
  default     = false
}
