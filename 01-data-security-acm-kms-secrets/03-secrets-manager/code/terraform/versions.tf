# Terraform and provider versions, plus default tags for every resource.
terraform {
  required_version = ">= 1.11.0" # 1.10+ S3 native locking; 1.11+ ephemeral values + write-only arguments

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Remote state. Values come from backend.hcl (see backend.hcl.example),
  # so no bucket names or account IDs are hard-coded here.
  backend "s3" {}
}

provider "aws" {
  region = var.region

  # Every resource gets these tags automatically (cost allocation + ownership).
  default_tags {
    tags = {
      Project     = var.project
      Environment = var.environment
      Owner       = var.owner
      CostCenter  = var.cost_center
      ManagedBy   = "terraform"
    }
  }
}
