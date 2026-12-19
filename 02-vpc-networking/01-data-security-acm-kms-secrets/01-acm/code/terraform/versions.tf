# Terraform and provider versions, plus default tags for every resource.
terraform {
  required_version = ">= 1.10.0" # 1.10+ supports S3 native state locking (use_lockfile)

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

# CloudFront only reads certificates from us-east-1 (N. Virginia).
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"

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
