# Inputs for the ShopFast AWS Config setup (recorder, rules, auto-remediation).

variable "region" {
  description = "AWS Region (Config is Regional: apply once per Region you use)"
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

variable "create_service_linked_role" {
  description = "Create AWSServiceRoleForConfig. Set false if it already exists in the account (common)."
  type        = bool
  default     = true
}

variable "record_all_resource_types" {
  description = "true = record every supported type (prod). false = only var.resource_types (cheap lab)."
  type        = bool
  default     = false
}

variable "resource_types" {
  description = "Types to record when record_all_resource_types = false"
  type        = list(string)
  default = [
    "AWS::EC2::SecurityGroup",
    "AWS::EC2::Instance",
    "AWS::EC2::Volume",
    "AWS::S3::Bucket",
    "AWS::CloudTrail::Trail",
    "AWS::SSM::ManagedInstanceInventory", # needed by ec2-instance-managed-by-systems-manager
  ]
}

variable "daily_resource_types" {
  description = "Noisy types recorded once a day instead of on every change (💰 $0.012 per daily CI vs $0.003 per change)"
  type        = list(string)
  default     = []
}

variable "include_global_resources" {
  description = "Record IAM users/roles/policies. Do this in ONE Region only, or you pay for them in every Region."
  type        = bool
  default     = false
}

variable "snapshot_frequency" {
  description = "How often a full configuration snapshot is written to S3"
  type        = string
  default     = "TwentyFour_Hours"
}

variable "required_tags" {
  description = "Tag keys every resource must have (REQUIRED_TAGS rule, up to 6)"
  type        = list(string)
  default     = ["Project", "Environment"]

  validation {
    condition     = length(var.required_tags) >= 1 && length(var.required_tags) <= 6
    error_message = "REQUIRED_TAGS supports 1 to 6 tag keys."
  }
}

variable "auto_remediate_ssh" {
  description = "Automatically remove 0.0.0.0/0 port 22 rules found by restricted-ssh (SSM Automation, 💰 $0.002 per step)"
  type        = bool
  default     = true
}

variable "alert_email" {
  description = "Email for NON_COMPLIANT notifications. Empty = no subscription."
  type        = string
  default     = ""
}
