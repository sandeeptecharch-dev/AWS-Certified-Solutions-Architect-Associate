# Advanced: Amazon VPC IPAM hands out non-overlapping CIDRs to every new VPC.
# COST: IPAM Free tier covers basic use in one account; the Advanced tier bills per
# active IP per hour (see https://aws.amazon.com/vpc/pricing/). Destroy after the lab.

terraform {
  required_version = ">= 1.10.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
  backend "s3" {} # see ../../../../02-vpc-foundations/code/terraform/backend.hcl.example
}

variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "environment" {
  type    = string
  default = "dev"
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project     = "shopfast"
      Environment = var.environment
      Owner       = "platform-team"
      ManagedBy   = "terraform"
    }
  }
}

# 1. The IPAM itself, operating in the Regions where VPCs will be created
resource "aws_vpc_ipam" "this" {
  description = "ShopFast IP address manager"
  tier        = "free" # "advanced" for multi-account / Organizations
  operating_regions {
    region_name = var.region
  }
  tags = { Name = "shopfast-ipam" }
}

# 2. Top-level pool: the whole company range 10.0.0.0/8
resource "aws_vpc_ipam_pool" "top" {
  address_family = "ipv4"
  ipam_scope_id  = aws_vpc_ipam.this.private_default_scope_id
  description    = "ShopFast global 10.0.0.0/8"
  tags           = { Name = "shopfast-top" }
}

resource "aws_vpc_ipam_pool_cidr" "top" {
  ipam_pool_id = aws_vpc_ipam_pool.top.id
  cidr         = "10.0.0.0/8"
}

# 3. Regional pool for Mumbai: every VPC here gets exactly a /16 from 10.0.0.0/12
resource "aws_vpc_ipam_pool" "mumbai" {
  address_family                    = "ipv4"
  ipam_scope_id                     = aws_vpc_ipam.this.private_default_scope_id
  source_ipam_pool_id               = aws_vpc_ipam_pool.top.id
  locale                            = var.region
  allocation_default_netmask_length = 16
  allocation_min_netmask_length     = 16
  allocation_max_netmask_length     = 20
  description                       = "ShopFast ap-south-1"
  tags                              = { Name = "shopfast-ap-south-1" }
}

resource "aws_vpc_ipam_pool_cidr" "mumbai" {
  ipam_pool_id = aws_vpc_ipam_pool.mumbai.id
  cidr         = "10.0.0.0/12" # 16 x /16 VPCs for this Region

  depends_on = [aws_vpc_ipam_pool_cidr.top]
}

# 4. A VPC that asks IPAM for its CIDR instead of hard-coding one (free resource)
resource "aws_vpc" "from_ipam" {
  ipv4_ipam_pool_id    = aws_vpc_ipam_pool.mumbai.id
  ipv4_netmask_length  = 16
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "shopfast-${var.environment}-vpc-ipam" }

  depends_on = [aws_vpc_ipam_pool_cidr.mumbai]
}

output "vpc_cidr_from_ipam" {
  description = "The CIDR IPAM chose, guaranteed not to overlap other pool allocations"
  value       = aws_vpc.from_ipam.cidr_block
}
