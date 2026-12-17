# ---- Common tags / location -------------------------------------------------------------
variable "region" {
  description = "AWS Region for every resource."
  type        = string
  default     = "ap-south-1"
}

variable "project" {
  description = "Project tag and name prefix."
  type        = string
  default     = "shopfast-lab292"
}

variable "environment" {
  description = "Environment tag."
  type        = string
  default     = "dev"
}

variable "owner" {
  description = "Owner tag (team or person)."
  type        = string
  default     = "platform-team"
}

variable "cost_center" {
  description = "CostCenter tag for cost allocation."
  type        = string
  default     = "networking"
}

# ---- Design ------------------------------------------------------------------------------
variable "az_count" {
  description = "How many AZs get an app subnet and a /28 TGW attachment subnet (2 for HA)."
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 1 && var.az_count <= 3
    error_message = "az_count must be 1, 2 or 3."
  }
}

variable "vpcs" {
  description = "Spoke VPCs. 'segment' picks the TGW route table each one is associated with."
  type        = map(object({ cidr = string, segment = string }))
  default = {
    prod   = { cidr = "10.0.0.0/16", segment = "prod" }
    dev    = { cidr = "10.2.0.0/16", segment = "nonprod" }
    shared = { cidr = "10.100.0.0/16", segment = "shared" }
  }

  validation {
    condition     = alltrue([for v in values(var.vpcs) : contains(["prod", "nonprod", "shared"], v.segment)])
    error_message = "segment must be prod, nonprod or shared."
  }
}

variable "propagations" {
  description = "Which segments' route tables learn which VPCs. Dev is NOT propagated into prod and vice versa."
  type        = map(list(string))
  default = {
    prod    = ["prod", "shared"]
    nonprod = ["dev", "shared"]
    shared  = ["prod", "dev", "shared"]
  }
}

variable "blackholes" {
  description = "Static blackhole routes per segment (belt and braces: non-prod can never reach prod)."
  type        = map(list(string))
  default = {
    nonprod = ["10.0.0.0/16"]
  }
}

variable "supernet" {
  description = "The range every VPC sends to the TGW (all ShopFast VPCs live in 10.0.0.0/8)."
  type        = string
  default     = "10.0.0.0/8"
}

variable "create_test_enis" {
  description = "Create one free, unattached ENI per VPC for Reachability Analyzer tests."
  type        = bool
  default     = true
}

variable "alarm_sns_topic_arn" {
  description = "Optional SNS topic for alarms (empty = alarms without actions)."
  type        = string
  default     = ""
}
