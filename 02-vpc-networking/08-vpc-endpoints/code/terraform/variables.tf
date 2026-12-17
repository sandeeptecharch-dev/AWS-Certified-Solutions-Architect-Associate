# Inputs for the ShopFast VPC endpoints lesson (2.8).
variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "name" {
  description = "Name prefix for every resource"
  type        = string
  default     = "shopfast-lab28"
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "azs" {
  description = "AZs with private app subnets (/20 each: 10.0.16.0, 10.0.32.0, 10.0.48.0)."
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b", "ap-south-1c"]
}

variable "endpoint_az_count" {
  description = <<-EOT
    How many AZs get an interface endpoint ENI. 💰 Each endpoint costs ~$0.013/hour PER AZ (ap-south-1).
    Lab/dev: 1. Production: length(var.azs), so every AZ keeps working if another AZ fails.
  EOT
  type        = number
  default     = 1

  validation {
    condition     = var.endpoint_az_count >= 1 && var.endpoint_az_count <= 3
    error_message = "endpoint_az_count must be between 1 and 3."
  }
}

variable "interface_services" {
  description = "Interface endpoints to create (short names). Each one is billed per hour per AZ."
  type        = list(string)
  default     = ["ssm", "ssmmessages", "ec2messages", "logs"]
  # Production ShopFast adds: ecr.api, ecr.dkr, monitoring, secretsmanager, kms, sts, kinesis-streams
}

variable "extra_s3_object_arns" {
  description = <<-EOT
    AWS-owned buckets that must stay reachable through the S3 gateway endpoint policy.
    ECR stores image layers in the 'starport' bucket; SSM uses its own buckets for agent updates and patching.
    Leave these in, or ECS image pulls and SSM patching break once you lock the endpoint policy.
  EOT
  type        = list(string)
  default = [
    "arn:aws:s3:::prod-ap-south-1-starport-layer-bucket/*",
    "arn:aws:s3:::aws-ssm-ap-south-1/*",
    "arn:aws:s3:::amazon-ssm-ap-south-1/*",
    "arn:aws:s3:::amazon-ssm-packages-ap-south-1/*",
    "arn:aws:s3:::ap-south-1-birdwatcher-prod/*",
    "arn:aws:s3:::patch-baseline-snapshot-ap-south-1/*",
  ]
}

variable "create_test_instance" {
  description = "Create a private t3.micro (💰 ~$0.0112/hour) with an SSM role to test the endpoints."
  type        = bool
  default     = true
}

variable "force_destroy_buckets" {
  description = "Lab only: let terraform destroy delete non-empty buckets. Set false in production."
  type        = bool
  default     = true
}

variable "alarm_sns_topic_arn" {
  description = "Optional SNS topic for PacketsDropped alarms (💰 $0.10/alarm/month). null = no alarms."
  type        = string
  default     = null
}

# Default tags (versions.tf)
variable "project" {
  type    = string
  default = "shopfast-lab28"
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "owner" {
  type    = string
  default = "platform-team"
}

variable "cost_center" {
  type    = string
  default = "shopfast-network"
}
