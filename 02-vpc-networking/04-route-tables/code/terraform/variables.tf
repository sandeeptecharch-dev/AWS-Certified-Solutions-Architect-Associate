# Inputs for the ShopFast routing layout.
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
  description = "AZs to use (3 for prod, 2 for labs)"
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b", "ap-south-1c"]
}

variable "public_cidrs" {
  type    = list(string)
  default = ["10.0.0.0/24", "10.0.1.0/24", "10.0.2.0/24"]
}

variable "app_cidrs" {
  type    = list(string)
  default = ["10.0.16.0/20", "10.0.32.0/20", "10.0.48.0/20"]
}

variable "data_cidrs" {
  type    = list(string)
  default = ["10.0.64.0/24", "10.0.65.0/24", "10.0.66.0/24"]
}

variable "payments_cidrs" {
  description = "Optional payments subnets (one per AZ, from the first AZ). They share the app route table of their AZ."
  type        = list(string)
  default     = []
}

variable "enable_nat_gateway" {
  description = "COSTS MONEY (~$0.056/hour each in ap-south-1). Creates one NAT gateway per AZ."
  type        = bool
  default     = false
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
