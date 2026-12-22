# Inputs for ShopFast's Firewall Manager policies. Apply from the Firewall Manager ADMIN account.

variable "region" {
  description = "AWS Region (policies are Regional: apply once per Region, 💰 $100 per policy per Region)"
  type        = string
  default     = "ap-south-1"
}

variable "project" {
  description = "Project tag"
  type        = string
  default     = "shopfast"
}

variable "environment" {
  description = "Environment tag"
  type        = string
  default     = "prod"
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

variable "enable_sg_audit" {
  description = "💰 $100/month. Find security groups that open SSH, RDP or databases to the world."
  type        = bool
  default     = true
}

variable "enable_network_firewall" {
  description = "💰 $100/month + about $288/month for EVERY firewall endpoint it creates. Off by default on purpose."
  type        = bool
  default     = false
}

variable "sg_audit_ou_ids" {
  description = "Organizational units (OUs) the security group audit covers"
  type        = list(string)
}

variable "network_firewall_ou_ids" {
  description = "OUs whose tagged VPCs get their own firewall (for example the acquired QuickCart accounts)"
  type        = list(string)
  default     = []

  validation {
    condition     = !var.enable_network_firewall || length(var.network_firewall_ou_ids) > 0
    error_message = "Give at least one OU when enable_network_firewall is true. An empty scope would mean the whole organization."
  }
}

variable "remediate" {
  description = "false = report only. true = Firewall Manager changes resources in member accounts. Start with false."
  type        = bool
  default     = false
}

variable "audit_sg_vpc_id" {
  description = "Any VPC in the admin account: home of the example (audit) security group. It is never attached to anything."
  type        = string
}

variable "blocked_world_ports" {
  description = "Ports that must never be open to 0.0.0.0/0 or ::/0"
  type        = map(number)
  default = {
    ssh        = 22
    rdp        = 3389
    mysql      = 3306
    postgresql = 5432
    redis      = 6379
  }
}

variable "firewall_subnet_cidrs" {
  description = "/28 ranges Firewall Manager may use for firewall subnets. They must be free inside each in-scope VPC."
  type        = list(string)
  default     = ["10.0.255.0/28", "10.0.255.16/28", "10.0.255.32/28"]
}

variable "home_net_cidrs" {
  description = "Private ranges of the in-scope VPCs (HOME_NET)"
  type        = list(string)
  default     = ["10.0.0.0/16"] # QuickCart's VPC: the same range as ShopFast prod, so it cannot join the Transit Gateway yet
}

variable "allowed_domains" {
  description = "HTTPS domains the in-scope VPCs may reach"
  type        = list(string)
  default     = ["api.razorpay.com", ".github.com", ".ap-south-1.amazonaws.com"]
}
