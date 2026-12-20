# Inputs for the lifecycle + Intelligent-Tiering example.

variable "log_retention_days" {
  description = "Delete logs after N days (2555 = 7 years, a common audit requirement)"
  type        = number
  default     = 2555

  validation {
    condition     = var.log_retention_days > 180
    error_message = "Must be longer than 180 days, the Deep Archive minimum duration."
  }
}

variable "noncurrent_versions_to_keep" {
  description = "How many old versions of each image to keep before expiring older ones"
  type        = number
  default     = 3
}

variable "enable_it_archive_tiers" {
  description = "Opt images/raw/ into Intelligent-Tiering Archive Access tiers (hours to read back). Only for data apps don't read directly."
  type        = bool
  default     = false
}

variable "force_destroy" {
  description = "Allow terraform destroy to delete a non-empty bucket. true only for labs."
  type        = bool
  default     = false
}
