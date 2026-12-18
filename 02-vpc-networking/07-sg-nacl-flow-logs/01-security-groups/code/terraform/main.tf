# ShopFast security group chain: ALB -> app (orders-api) -> Aurora / ElastiCache / VPC endpoints.
# Every rule inside the VPC references a security group, never an IP range.
# Cost: security groups are free.

# ---- VPC (only when no vpc_id is given) ---------------------------------------------------
resource "aws_vpc" "lab" {
  count                = var.vpc_id == null ? 1 : 0
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.project}-${var.environment}-sg-lab" }
}

locals {
  vpc_id = var.vpc_id != null ? var.vpc_id : aws_vpc.lab[0].id
  prefix = "${var.project}-${var.environment}"

  # One SG per role. Descriptions show up in the console and in audits.
  groups = {
    alb       = "Public ALB: HTTPS from CloudFront only"
    app       = "orders-api ECS tasks: traffic from the ALB only"
    db        = "Aurora PostgreSQL: from orders-api only, no outbound"
    cache     = "ElastiCache: from orders-api only, no outbound"
    endpoints = "Interface VPC endpoints: HTTPS from orders-api"
  }

  # Every rule has the same shape. Exactly one of ref (an SG key), cidr or pl (prefix list) is set.
  cloudfront_pl = var.alb_ingress_from_cloudfront_only ? data.aws_ec2_managed_prefix_list.cloudfront[0].id : null

  ingress = {
    alb_https          = { sg = "alb", port = 443, ref = null, cidr = local.cloudfront_pl == null ? "0.0.0.0/0" : null, pl = local.cloudfront_pl, desc = "HTTPS from CloudFront edge (or internet in labs)" }
    app_from_alb       = { sg = "app", port = var.app_port, ref = "alb", cidr = null, pl = null, desc = "ALB to orders-api" }
    db_from_app        = { sg = "db", port = var.db_port, ref = "app", cidr = null, pl = null, desc = "orders-api to Aurora" }
    cache_from_app     = { sg = "cache", port = var.cache_port, ref = "app", cidr = null, pl = null, desc = "orders-api to cache" }
    endpoints_from_app = { sg = "endpoints", port = 443, ref = "app", cidr = null, pl = null, desc = "orders-api to AWS APIs via endpoints" }
  }

  # Outbound rules. db, cache and endpoints have NONE: they only answer (stateful replies are allowed).
  egress_all = {
    alb_to_app       = { sg = "alb", port = var.app_port, ref = "app", cidr = null, desc = "ALB to orders-api" }
    app_to_db        = { sg = "app", port = var.db_port, ref = "db", cidr = null, desc = "orders-api to Aurora" }
    app_to_cache     = { sg = "app", port = var.cache_port, ref = "cache", cidr = null, desc = "orders-api to cache" }
    app_to_endpoints = { sg = "app", port = 443, ref = "endpoints", cidr = null, desc = "orders-api to VPC endpoints" }
    app_to_internet  = { sg = "app", port = 443, ref = null, cidr = "0.0.0.0/0", desc = "Payment gateway over HTTPS (via NAT)" }
  }
  egress = { for k, r in local.egress_all : k => r if k != "app_to_internet" || var.app_internet_https }
}

# AWS-managed list of CloudFront origin-facing IP ranges (counts as ~55 rules toward the SG quota).
data "aws_ec2_managed_prefix_list" "cloudfront" {
  count = var.alb_ingress_from_cloudfront_only ? 1 : 0
  name  = "com.amazonaws.global.cloudfront.origin-facing"
}

# ---- Security groups ----------------------------------------------------------------------
resource "aws_security_group" "this" {
  for_each    = local.groups
  name        = "${local.prefix}-${each.key}-sg"
  description = each.value
  vpc_id      = local.vpc_id
  tags        = { Name = "${local.prefix}-${each.key}-sg", Tier = each.key }

  # Terraform removes AWS's default "allow all outbound" rule because no egress block is set here.
  # Rules live in separate resources below (one resource per rule).
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "this" {
  for_each          = local.ingress
  security_group_id = aws_security_group.this[each.value.sg].id
  description       = each.value.desc
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port

  referenced_security_group_id = each.value.ref == null ? null : aws_security_group.this[each.value.ref].id
  cidr_ipv4                    = each.value.cidr
  prefix_list_id               = each.value.pl

  tags = { Name = each.key }
}

resource "aws_vpc_security_group_egress_rule" "this" {
  for_each          = local.egress
  security_group_id = aws_security_group.this[each.value.sg].id
  description       = each.value.desc
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port

  referenced_security_group_id = each.value.ref == null ? null : aws_security_group.this[each.value.ref].id
  cidr_ipv4                    = each.value.cidr

  tags = { Name = each.key }
}

# ---- Lock the default SG ------------------------------------------------------------------
# Declaring it with no ingress/egress blocks makes Terraform delete all of its rules.
resource "aws_default_security_group" "locked" {
  count  = var.lock_default_sg ? 1 : 0
  vpc_id = local.vpc_id
  tags   = { Name = "${local.prefix}-default-sg-DO-NOT-USE" }
}
