# ShopFast CIDR plan for every environment, computed by Terraform with NO AWS calls.
# Free, no credentials:  terraform init && terraform apply -auto-approve && terraform output
# Later lessons feed these values straight into aws_vpc / aws_subnet resources.

terraform {
  required_version = ">= 1.10.0"
}

variable "environments" {
  description = "One VPC per environment. CIDRs come from the company plan (10.0.0.0/8 -> Mumbai 10.0.0.0/12)."
  type = map(object({
    vpc_cidr = string
    az_count = number
  }))
  default = {
    prod    = { vpc_cidr = "10.0.0.0/16", az_count = 3 }
    staging = { vpc_cidr = "10.1.0.0/16", az_count = 3 }
    dev     = { vpc_cidr = "10.2.0.0/16", az_count = 2 } # 2 AZs to save cost
  }

  validation {
    condition     = alltrue([for e in values(var.environments) : can(cidrhost(e.vpc_cidr, 0)) && endswith(e.vpc_cidr, "/16")])
    error_message = "Every vpc_cidr must be a valid /16, e.g. 10.0.0.0/16."
  }
}

variable "azs" {
  description = "Availability Zones in ap-south-1"
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b", "ap-south-1c"]
}

variable "pods_cidr" {
  description = "Secondary CIDR for EKS pods (same in every VPC; pods reach other networks via private NAT)"
  type        = string
  default     = "100.64.0.0/16"
}

locals {
  # cidrsubnet(base, newbits, netnum):  /16 + 8 = /24,  /16 + 4 = /20,  /16 + 1 = /17,  /16 + 2 = /18
  plan = {
    for env, e in var.environments : env => {
      vpc    = e.vpc_cidr
      public = { for i in range(e.az_count) : var.azs[i] => cidrsubnet(e.vpc_cidr, 8, i) }      # x.x.0-2.0/24
      app    = { for i in range(e.az_count) : var.azs[i] => cidrsubnet(e.vpc_cidr, 4, i + 1) }  # x.x.16/32/48.0/20
      data   = { for i in range(e.az_count) : var.azs[i] => cidrsubnet(e.vpc_cidr, 8, 64 + i) } # x.x.64-66.0/24
      spare  = cidrsubnet(e.vpc_cidr, 1, 1)                                                     # x.x.128.0/17
      pods   = { for i in range(e.az_count) : var.azs[i] => cidrsubnet(var.pods_cidr, 2, i) }   # 100.64.0/64/128.0/18
    }
  }
}

output "plan" {
  description = "Subnets per environment and AZ"
  value       = local.plan
}

output "usable_ips_per_subnet" {
  description = "Total minus the 5 IPs AWS reserves in every subnet"
  value = {
    public_24 = pow(2, 32 - 24) - 5 # 251
    app_20    = pow(2, 32 - 20) - 5 # 4091
    data_24   = pow(2, 32 - 24) - 5 # 251
    pods_18   = pow(2, 32 - 18) - 5 # 16379
  }
}

output "first_usable_ip" {
  description = "cidrhost() picks one address; .4 is the first one AWS lets you use"
  value       = { for env, p in local.plan : env => { for az, c in p.app : az => cidrhost(c, 4) } }
}
