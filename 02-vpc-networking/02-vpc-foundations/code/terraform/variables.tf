variable "region" {
  description = "AWS Region for the VPC"
  type        = string
  default     = "ap-south-1"
}

variable "project" {
  description = "Project name, used in Name tags"
  type        = string
  default     = "shopfast"
}

variable "environment" {
  description = "Environment: dev, staging or prod"
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be dev, staging or prod."
  }
}

variable "owner" {
  description = "Team that owns these resources"
  type        = string
  default     = "platform-team"
}

variable "cost_center" {
  description = "Cost center for billing reports"
  type        = string
  default     = "cc-1001"
}

variable "vpc_cidr" {
  description = "VPC CIDR. Must be a /16 for the subnet math below, and must not overlap other VPCs."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0)) && endswith(var.vpc_cidr, "/16")
    error_message = "vpc_cidr must be a valid /16, e.g. 10.0.0.0/16."
  }
}

variable "az_count" {
  description = "Number of Availability Zones to use (2 for labs, 3 for prod)"
  type        = number
  default     = 3

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3
    error_message = "az_count must be 2 or 3."
  }
}

variable "enable_nat_gateway" {
  description = "Create NAT gateway(s) for outbound internet from app subnets. COSTS MONEY (hourly + per GB)."
  type        = bool
  default     = false
}

variable "single_nat_gateway" {
  description = "true = one shared NAT (cheap, not HA; dev only). false = one NAT per AZ (prod)."
  type        = bool
  default     = true
}
