# ---- Common tags / location -------------------------------------------------------------
variable "region" {
  description = "AWS Region for every resource."
  type        = string
  default     = "ap-south-1"
}

variable "project" {
  description = "Project tag and name prefix."
  type        = string
  default     = "shopfast-lab291"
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

# ---- Lab design ---------------------------------------------------------------------------
variable "vpcs" {
  description = "VPCs to create. CIDRs follow the ShopFast plan from lesson 2.1 and must not overlap."
  type        = map(object({ cidr = string }))
  default = {
    prod     = { cidr = "10.0.0.0/16" }
    shared   = { cidr = "10.100.0.0/16" }
    payments = { cidr = "10.3.0.0/16" }
  }

  validation {
    condition     = alltrue([for v in values(var.vpcs) : can(cidrnetmask(v.cidr))])
    error_message = "Every VPC needs a valid IPv4 CIDR such as 10.0.0.0/16."
  }
}

variable "peerings" {
  description = "Peerings to create: a = requester VPC key, b = accepter VPC key. Default is a chain prod-shared-payments (no prod-payments link) to show that peering is NOT transitive."
  type        = map(object({ a = string, b = string }))
  default = {
    prod-shared     = { a = "prod", b = "shared" }
    shared-payments = { a = "shared", b = "payments" }
  }
}

variable "create_test_enis" {
  description = "Create one free, unattached ENI per VPC as a source/destination for Reachability Analyzer."
  type        = bool
  default     = true
}
