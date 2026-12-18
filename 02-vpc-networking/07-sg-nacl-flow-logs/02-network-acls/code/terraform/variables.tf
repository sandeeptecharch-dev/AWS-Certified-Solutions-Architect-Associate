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

# ---- Network layout (ShopFast plan from lessons 2.1 and 2.3) --------------------------------
variable "vpc_cidr" {
  description = "VPC CIDR block."
  type        = string
  default     = "10.0.0.0/16"
}

variable "subnets" {
  description = "Per AZ: public, app and data subnet CIDRs."
  type = map(object({
    public = string
    app    = string
    data   = string
  }))
  default = {
    "ap-south-1a" = { public = "10.0.0.0/24", app = "10.0.16.0/20", data = "10.0.64.0/24" }
    "ap-south-1b" = { public = "10.0.1.0/24", app = "10.0.32.0/20", data = "10.0.65.0/24" }
    "ap-south-1c" = { public = "10.0.2.0/24", app = "10.0.48.0/20", data = "10.0.66.0/24" }
  }

  validation {
    condition     = length(var.subnets) >= 2 && length(var.subnets) <= 9
    error_message = "Use 2 to 9 AZs (rule numbers leave room for up to 9 per block)."
  }
}

# ---- Rules --------------------------------------------------------------------------------
variable "app_port" {
  description = "Port the app containers listen on (ALB -> app)."
  type        = number
  default     = 8080
}

variable "data_ports" {
  description = "Ports the data tier accepts from the app tier (Aurora PostgreSQL, ElastiCache)."
  type        = list(number)
  default     = [5432, 6379]

  validation {
    condition     = length(var.data_ports) <= 4
    error_message = "Keep the data NACL small: at most 4 data ports."
  }
}

variable "blocked_cidrs" {
  description = "Emergency deny list for the public NACL (scrapers, attack sources). Rules 10-49, checked before any allow."
  type        = list(string)
  default     = ["203.0.113.0/24"] # TEST-NET-3 documentation range; replace with real offenders

  validation {
    condition     = length(var.blocked_cidrs) <= 10
    error_message = "At most 10 deny entries: a NACL has 20 inbound rules by default. Use AWS WAF IP sets for long lists."
  }
}
