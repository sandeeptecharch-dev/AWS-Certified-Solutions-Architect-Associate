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
  default     = "network"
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

# ---- Direct Connect design ------------------------------------------------------------------
variable "transit_gateway_id" {
  description = "Existing ShopFast TGW (from 2.9.2) to associate with the DX gateway."
  type        = string
}

variable "dxgw_asn" {
  description = "Amazon-side ASN of the DX gateway. Must differ from the TGW ASN (64512)."
  type        = number
  default     = 64513
}

variable "onprem_asn" {
  description = "BGP ASN of the warehouse routers."
  type        = number
  default     = 65020
}

variable "allowed_prefixes" {
  description = "AWS prefixes advertised to on-prem through the DX gateway (summarise to stay under VIF prefix limits)."
  type        = list(string)
  default     = ["10.0.0.0/14", "10.100.0.0/16"]
}

variable "dx_connections" {
  description = "Existing DX connections (one per DX location for high resiliency) and the VLAN for each transit VIF."
  type = map(object({
    connection_id = string
    vlan          = number
  }))
  default = {
    a = { connection_id = "dxcon-<LOCATION_1_ID>", vlan = 101 }
    b = { connection_id = "dxcon-<LOCATION_2_ID>", vlan = 102 }
  }
}

variable "bgp_auth_keys" {
  description = "Optional BGP MD5 keys per connection key (store in a secret manager, pass via TF_VAR_*). Empty = AWS generates one."
  type        = map(string)
  default     = {}
  sensitive   = true
}

variable "alarm_sns_topic_arn" {
  description = "Optional SNS topic for DX alarms."
  type        = string
  default     = ""
}
