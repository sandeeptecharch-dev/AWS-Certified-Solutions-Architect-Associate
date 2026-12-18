# ---- Common tags / location -------------------------------------------------------------
variable "region" {
  description = "AWS Region for every resource."
  type        = string
  default     = "ap-south-1"
}

variable "project" {
  description = "Project tag and name prefix."
  type        = string
  default     = "shopfast"
}

variable "environment" {
  description = "Environment tag (prod, staging, dev)."
  type        = string
  default     = "prod"
}

variable "owner" {
  description = "Owner tag (team or person)."
  type        = string
  default     = "platform-team"
}

variable "cost_center" {
  description = "CostCenter tag for cost allocation."
  type        = string
  default     = "ecommerce"
}

# ---- Network ------------------------------------------------------------------------------
variable "vpc_id" {
  description = "Existing VPC to put the security groups in. Leave null to create a small lab VPC (free)."
  type        = string
  default     = null
}

variable "vpc_cidr" {
  description = "CIDR of the lab VPC (used only when vpc_id is null). ShopFast plan from lesson 2.1."
  type        = string
  default     = "10.0.0.0/16"
}

variable "lock_default_sg" {
  description = "Remove every rule from the VPC's default security group (Security Hub EC2.2)."
  type        = bool
  default     = true
}

# ---- Rules --------------------------------------------------------------------------------
variable "alb_ingress_from_cloudfront_only" {
  description = "true: the ALB accepts 443 only from the CloudFront origin-facing prefix list. false: from 0.0.0.0/0."
  type        = bool
  default     = true
}

variable "app_port" {
  description = "Port the orders-api containers listen on."
  type        = number
  default     = 8080
}

variable "db_port" {
  description = "Aurora PostgreSQL port."
  type        = number
  default     = 5432
}

variable "cache_port" {
  description = "ElastiCache (Redis/Valkey) port."
  type        = number
  default     = 6379
}

variable "app_internet_https" {
  description = "Let app tasks call HTTPS on the internet (payment gateway, via NAT). Set false for fully private apps."
  type        = bool
  default     = true
}
