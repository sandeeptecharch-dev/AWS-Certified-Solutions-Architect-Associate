# Inputs for the ShopFast NAT gateway lesson.
variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "name" {
  description = "Name prefix for every resource"
  type        = string
  default     = "shopfast-prod"
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "azs" {
  description = "AZs with private app subnets. Production uses 3; the lab uses 2 to halve the NAT bill."
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b", "ap-south-1c"]
}

variable "nat_mode" {
  description = <<-EOT
    How private subnets reach the internet (all COST MONEY, ~$0.056/hour per NAT or per active AZ):
      single   = one zonal NAT in the first AZ (cheap, NOT highly available, cross-AZ charges)
      per_az   = one zonal NAT per AZ, each AZ routes to its own NAT (classic production HA)
      regional = one regional NAT gateway for the VPC, no public subnets needed (Nov 2025+)
      none     = no NAT (private subnets are isolated)
  EOT
  type        = string
  default     = "per_az"

  validation {
    condition     = contains(["single", "per_az", "regional", "none"], var.nat_mode)
    error_message = "nat_mode must be one of: single, per_az, regional, none."
  }
}

variable "enable_gateway_endpoints" {
  description = "FREE S3 and DynamoDB gateway endpoints, so that traffic skips the NAT per-GB fee"
  type        = bool
  default     = true
}

variable "create_test_instances" {
  description = "COSTS MONEY (~$0.0112/hour each). One t3.micro per app subnet to test outbound access via SSM."
  type        = bool
  default     = false
}

variable "alarm_sns_topic_arn" {
  description = "Optional SNS topic for NAT alarms (ErrorPortAllocation, PacketsDropCount). Empty = alarm with no action."
  type        = string
  default     = ""
}

# Tag inputs used by default_tags in versions.tf
variable "project" {
  type    = string
  default = "shopfast"
}
variable "environment" {
  type    = string
  default = "prod"
}
variable "owner" {
  type    = string
  default = "platform-team"
}
variable "cost_center" {
  type    = string
  default = "platform"
}
