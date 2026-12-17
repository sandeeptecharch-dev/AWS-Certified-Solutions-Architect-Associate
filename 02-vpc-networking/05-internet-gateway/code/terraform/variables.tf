# Inputs for the ShopFast Internet Gateway lesson.
variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "name" {
  description = "Name prefix for every resource"
  type        = string
  default     = "shopfast-prod"
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "az" {
  description = "AZ for the public subnet"
  type        = string
  default     = "ap-south-1a"
}

variable "public_subnet_cidr" {
  type    = string
  default = "10.0.0.0/24"
}

variable "create_web_server" {
  description = "COSTS MONEY (~$0.0112/hour t3.micro + $0.005/hour public IPv4). Launches the campaign landing page."
  type        = bool
  default     = false
}

variable "assign_public_ip" {
  description = "Give the instance a public IPv4 at launch (key 3). false reproduces the launch-day incident."
  type        = bool
  default     = false
}

variable "attach_elastic_ip" {
  description = "Attach a static Elastic IP to the web server (the fix that needs no rebuild). $0.005/hour."
  type        = bool
  default     = false
}

variable "allowed_http_cidrs" {
  description = "Who may reach port 80. 0.0.0.0/0 for a public landing page."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

# Tag inputs used by default_tags in versions.tf
variable "project" {
  type    = string
  default = "shopfast"
}
variable "environment" {
  type    = string
  default = "prod"
}
variable "owner" {
  type    = string
  default = "platform-team"
}
variable "cost_center" {
  type    = string
  default = "marketing"
}
