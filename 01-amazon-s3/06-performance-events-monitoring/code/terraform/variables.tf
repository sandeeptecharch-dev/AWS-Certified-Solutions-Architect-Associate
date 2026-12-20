# Inputs for the image-upload event pipeline.

variable "upload_prefix" {
  description = "Prefix that triggers processing. The resizer must write somewhere ELSE (no loops)."
  type        = string
  default     = "images/uploads/"
}

variable "upload_suffix" {
  description = "Suffix filter for the notification"
  type        = string
  default     = ".jpg"
}

variable "large_upload_bytes" {
  description = "EventBridge rule fires for uploads bigger than this (bytes)"
  type        = number
  default     = 20971520 # 20 MB
}

variable "enable_request_metrics" {
  description = "Per-minute CloudWatch request metrics for the upload prefix (💰 ~$0.30 per metric per month) + 5xx alarm"
  type        = bool
  default     = true
}

variable "alarm_sns_topic_arn" {
  description = "Optional SNS topic for alarms"
  type        = string
  default     = ""
}

variable "force_destroy" {
  description = "Allow terraform destroy to delete a non-empty bucket. true only for labs."
  type        = bool
  default     = false
}
