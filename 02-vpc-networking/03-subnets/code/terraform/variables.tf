# Inputs for the ShopFast subnet layout.
variable "region" {
  description = "AWS Region"
  type        = string
  default     = "ap-south-1"
}

variable "name" {
  description = "Name prefix for every resource"
  type        = string
  default     = "shopfast-prod"
}

variable "vpc_cidr" {
  description = "VPC CIDR block (plan it once, see lesson 2.1)"
  type        = string
  default     = "10.0.0.0/16"
}

variable "azs" {
  description = "Availability Zones to use. 3 for production, 2 for dev and labs."
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b", "ap-south-1c"]
}

variable "tiers" {
  description = "Subnet tiers. One CIDR per AZ, in the same order as var.azs."
  type = map(object({
    cidrs = list(string)
  }))
  default = {
    public = { cidrs = ["10.0.0.0/24", "10.0.1.0/24", "10.0.2.0/24"] }
    app    = { cidrs = ["10.0.16.0/20", "10.0.32.0/20", "10.0.48.0/20"] }
    data   = { cidrs = ["10.0.64.0/24", "10.0.65.0/24", "10.0.66.0/24"] }
  }

  validation {
    condition     = alltrue([for t in values(var.tiers) : length(t.cidrs) == length(var.azs)])
    error_message = "Each tier needs exactly one CIDR per AZ."
  }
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
  default = "ecommerce"
}
