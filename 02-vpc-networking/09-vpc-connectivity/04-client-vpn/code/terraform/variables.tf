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
  description = "Environment tag."
  type        = string
  default     = "shared"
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

# ---- Where the endpoint lives --------------------------------------------------------------
variable "vpc_id" {
  description = "shared-services VPC (10.100.0.0/16) that hosts the endpoint."
  type        = string
}

variable "association_subnet_ids" {
  description = "One private subnet per AZ (2 for HA). 💰 Each association costs $0.15/hour in ap-south-1."
  type        = list(string)

  validation {
    condition     = length(var.association_subnet_ids) >= 1 && length(var.association_subnet_ids) <= 3
    error_message = "Give 1 to 3 subnets (2 recommended, in different AZs)."
  }
}

variable "client_cidr" {
  description = "IPs handed to laptops. /12 to /22, must not overlap any VPC, on-prem or common home ranges."
  type        = string
  default     = "172.21.0.0/22"

  validation {
    condition     = tonumber(split("/", var.client_cidr)[1]) >= 12 && tonumber(split("/", var.client_cidr)[1]) <= 22
    error_message = "client_cidr must be between /12 and /22."
  }
}

# ---- Identity ------------------------------------------------------------------------------
variable "server_certificate_arn" {
  description = "ACM certificate for the VPN server (same Region)."
  type        = string
}

variable "saml_provider_arn" {
  description = "IAM SAML identity provider for IAM Identity Center / Okta (user login with MFA)."
  type        = string
}

variable "self_service_saml_provider_arn" {
  description = "Optional separate SAML provider for the self-service portal (empty = portal off)."
  type        = string
  default     = ""
}

# ---- Who can reach what ------------------------------------------------------------------
variable "authorization_rules" {
  description = "Group ID from your identity provider -> CIDRs that group may reach. No group gets prod."
  type = map(object({
    group_id = string
    cidrs    = list(string)
  }))
  default = {
    devops = {
      group_id = "<DEVOPS_GROUP_ID>"
      cidrs    = ["10.1.0.0/16", "10.100.0.0/16"] # staging + shared services
    }
    support = {
      group_id = "<SUPPORT_GROUP_ID>"
      cidrs    = ["10.100.32.0/20"] # admin tools only
    }
  }
}

variable "routed_cidrs" {
  description = "Destinations added to the endpoint route table (beyond the local VPC). Reached through the VPC's TGW route."
  type        = list(string)
  default     = ["10.1.0.0/16"]
}

variable "allowed_ports" {
  description = "TCP ports VPN users may open towards targets (SG on the endpoint ENIs)."
  type        = list(number)
  default     = [22, 443, 5432]
}

variable "session_timeout_hours" {
  description = "Force re-login after this many hours (8, 10, 12 or 24)."
  type        = number
  default     = 8
}

variable "log_retention_days" {
  description = "Connection log retention (audits often need 365)."
  type        = number
  default     = 365
}
