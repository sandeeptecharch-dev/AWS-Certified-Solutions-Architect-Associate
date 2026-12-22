# Inputs for versioning + CRR (Mumbai → Singapore) + optional Object Lock backup bucket.

variable "dr_region" {
  description = "Region for the replica bucket"
  type        = string
  default     = "ap-southeast-1"
}

variable "replica_storage_class" {
  description = "Storage class for replicas (cheaper than the source is fine for DR)"
  type        = string
  default     = "STANDARD_IA"
}

variable "enable_rtc" {
  description = "Replication Time Control: 99.99 % within 15 minutes (SLA) + metrics. 💰 +$0.015/GB"
  type        = bool
  default     = false
}

variable "noncurrent_days" {
  description = "Delete noncurrent versions after N days (both buckets)"
  type        = number
  default     = 30
}

variable "create_backup_vault" {
  description = "Create an Object Lock bucket for backups"
  type        = bool
  default     = false
}

variable "object_lock_mode" {
  description = "GOVERNANCE (override possible) or COMPLIANCE (nobody can delete early, not even root). Use GOVERNANCE in labs."
  type        = string
  default     = "GOVERNANCE"

  validation {
    condition     = contains(["GOVERNANCE", "COMPLIANCE"], var.object_lock_mode)
    error_message = "object_lock_mode must be GOVERNANCE or COMPLIANCE."
  }
}

variable "object_lock_days" {
  description = "Default retention for new objects in the backup vault"
  type        = number
  default     = 1
}

variable "force_destroy" {
  description = "Allow terraform destroy to delete non-empty buckets. true only for labs (does not bypass Object Lock)."
  type        = bool
  default     = false
}
