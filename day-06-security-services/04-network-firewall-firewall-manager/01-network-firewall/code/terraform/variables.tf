# Inputs for ShopFast's central inspection firewall (attached straight to the Transit Gateway).

variable "region" {
  description = "AWS Region (the firewall and the Transit Gateway must be in the same Region)"
  type        = string
  default     = "ap-south-1"
}

variable "project" {
  description = "Project tag"
  type        = string
  default     = "shopfast"
}

variable "environment" {
  description = "Environment tag (prod, staging, dev, lab)"
  type        = string
  default     = "prod"
}

variable "owner" {
  description = "Owner tag"
  type        = string
  default     = "network-team"
}

variable "cost_center" {
  description = "CostCenter tag"
  type        = string
  default     = "cc-1001"
}

variable "transit_gateway_id" {
  description = "Existing Transit Gateway (built in lesson 2.9), owned by this account"
  type        = string
}

variable "availability_zone_ids" {
  description = "AZ IDs for the firewall. 💰 $0.395 per hour EACH. Use every AZ where the Transit Gateway has attachments."
  type        = set(string)
  default     = ["aps1-az1", "aps1-az2", "aps1-az3"]

  validation {
    condition     = length(var.availability_zone_ids) >= 1
    error_message = "Give at least one AZ ID (two or more for production)."
  }
}

variable "spokes" {
  description = "VPCs whose traffic must be inspected: CIDR + Transit Gateway VPC attachment ID"
  type = map(object({
    cidr          = string
    attachment_id = string
  }))

  validation {
    condition     = alltrue([for s in var.spokes : can(cidrhost(s.cidr, 0))])
    error_message = "Every spoke needs a valid IPv4 CIDR."
  }
}

variable "egress_attachment_id" {
  description = "Transit Gateway attachment of the egress VPC (NAT gateways + internet gateway)"
  type        = string
}

variable "cutover" {
  description = "false = build everything but leave live traffic alone. true = move spokes and egress VPC onto the inspected path (short outage: use a change window)."
  type        = bool
  default     = false
}

variable "payments_cidr" {
  description = "Payments VPC (PCI scope)"
  type        = string
  default     = "10.3.0.0/16"
}

variable "payments_client_cidrs" {
  description = "Only these subnets may call the payments API on 443 (prod app subnets)"
  type        = list(string)
  default     = ["10.0.16.0/20", "10.0.32.0/20", "10.0.48.0/20"]
}

variable "prod_cidr" {
  description = "Prod VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "nonprod_cidrs" {
  description = "Staging and dev VPCs: never allowed to start connections to prod or payments"
  type        = list(string)
  default     = ["10.1.0.0/16", "10.2.0.0/16"]
}

variable "allowed_domains" {
  description = "Domains workloads may reach over HTTPS. A leading dot also matches all subdomains."
  type        = list(string)
  default = [
    "api.razorpay.com",
    "registry.npmjs.org",
    "pypi.org",
    "files.pythonhosted.org",
    ".github.com",
    ".ap-south-1.amazonaws.com", # Regional AWS APIs that have no VPC endpoint yet
  ]
}

variable "enable_active_threat_defense" {
  description = "Add the AWS managed AttackInfrastructure rule group. 💰 $0.005 per GB extra."
  type        = bool
  default     = true
}

variable "protect_from_changes" {
  description = "Delete, policy-change and AZ-change protection. Set false (and apply) before terraform destroy."
  type        = bool
  default     = true
}

variable "alert_log_retention_days" {
  description = "CloudWatch Logs retention for ALERT logs"
  type        = number
  default     = 90
}

variable "flow_log_retention_days" {
  description = "Days to keep FLOW logs in S3 (moved to Glacier Instant Retrieval after 90 days if kept longer)"
  type        = number
  default     = 365
}

variable "blocked_alarm_threshold" {
  description = "Alarm when this many connections are blocked in 5 minutes"
  type        = number
  default     = 100
}

variable "alert_email" {
  description = "Email for alarms. Empty = no subscription."
  type        = string
  default     = ""
}
