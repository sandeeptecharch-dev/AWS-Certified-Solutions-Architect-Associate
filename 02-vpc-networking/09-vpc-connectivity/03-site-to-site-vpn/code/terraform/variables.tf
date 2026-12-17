# ---- Common tags / location -------------------------------------------------------------
variable "region" {
  description = "AWS Region for every resource."
  type        = string
  default     = "ap-south-1"
}

variable "project" {
  description = "Project tag and name prefix."
  type        = string
  default     = "shopfast-lab293"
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

# ---- AWS side ----------------------------------------------------------------------------
variable "vpc_cidr" {
  description = "The prod VPC that the warehouse needs to reach."
  type        = string
  default     = "10.0.0.0/16"
}

variable "tgw_asn" {
  description = "Amazon-side BGP ASN of the Transit Gateway."
  type        = number
  default     = 64512
}

# ---- Warehouse (on-premises) side ----------------------------------------------------------
variable "customer_gateway_ip" {
  description = "PUBLIC IPv4 of the warehouse router. For the lab use your own public IP (curl https://checkip.amazonaws.com). Tunnels stay DOWN until a real IPsec device answers."
  type        = string

  validation {
    # Must look like IPv4 and must not be RFC 1918, CGNAT (100.64/10) or loopback
    condition = (
      can(regex("^[0-9]{1,3}(\\.[0-9]{1,3}){3}$", var.customer_gateway_ip)) &&
      !can(regex("^(10\\.|192\\.168\\.|127\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.|100\\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\\.)", var.customer_gateway_ip))
    )
    error_message = "customer_gateway_ip must be a public IPv4 address (not RFC 1918, CGNAT or loopback)."
  }
}

variable "customer_gateway_asn" {
  description = "BGP ASN of the warehouse router (private range 64512-65534)."
  type        = number
  default     = 65020
}

variable "onprem_cidr" {
  description = "Warehouse network (lesson 2.1 plan). Must not overlap any VPC."
  type        = string
  default     = "172.20.0.0/16"
}

variable "tunnel_bandwidth" {
  description = "standard (up to 1.25 Gbps per tunnel) or large (up to 5 Gbps, TGW/Cloud WAN only, 💰 $0.60/hour in Mumbai)."
  type        = string
  default     = "standard"

  validation {
    condition     = contains(["standard", "large"], var.tunnel_bandwidth)
    error_message = "tunnel_bandwidth must be standard or large."
  }
}

variable "log_retention_days" {
  description = "Retention for VPN tunnel logs."
  type        = number
  default     = 30
}

variable "alarm_sns_topic_arn" {
  description = "Optional SNS topic for tunnel-down alarms (empty = alarms without actions)."
  type        = string
  default     = ""
}
