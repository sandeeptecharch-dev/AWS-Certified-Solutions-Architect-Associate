# ShopFast network ACLs: one NACL per tier (public, app, data) as guard rails behind the security groups.
# NACLs are STATELESS: every allow in one direction needs a matching allow for the replies
# (ephemeral ports 1024-65535) in the other direction.
# Cost: VPC, subnets and NACLs are free.

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${local.prefix}-vpc" }
}

locals {
  prefix = "${var.project}-${var.environment}"
  azs    = sort(keys(var.subnets))
  tiers  = ["public", "app", "data"]

  # subnet key "public-ap-south-1a" -> { tier, az, cidr }
  subnet_list = flatten([for az in local.azs : [for t in local.tiers : {
    key = "${t}-${az}", tier = t, az = az, cidr = var.subnets[az][t]
  }]])

  public_cidrs = [for az in local.azs : var.subnets[az].public]
  app_cidrs    = [for az in local.azs : var.subnets[az].app]
  data_cidrs   = [for az in local.azs : var.subnets[az].data]

  # Rule shape: nacl, egress, num, proto ("tcp" or "-1"), action, cidr, from, to
  rules = concat(
    # ---------------- PUBLIC (ALB + NAT gateways) ----------------
    [for i, c in var.blocked_cidrs : { nacl = "public", egress = false, num = 10 + i, proto = "-1", action = "deny", cidr = c, from = 0, to = 0 }],
    [
      { nacl = "public", egress = false, num = 100, proto = "tcp", action = "allow", cidr = "0.0.0.0/0", from = 443, to = 443 },    # customers (HTTPS)
      { nacl = "public", egress = false, num = 110, proto = "tcp", action = "allow", cidr = "0.0.0.0/0", from = 80, to = 80 },      # HTTP -> HTTPS redirect
      { nacl = "public", egress = false, num = 120, proto = "tcp", action = "allow", cidr = "0.0.0.0/0", from = 1024, to = 65535 }, # replies from the internet to NAT / ALB
      { nacl = "public", egress = false, num = 130, proto = "-1", action = "allow", cidr = var.vpc_cidr, from = 0, to = 0 },        # app tier traffic to the NAT gateways + ALB targets' replies
      { nacl = "public", egress = true, num = 100, proto = "tcp", action = "allow", cidr = "0.0.0.0/0", from = 1024, to = 65535 },  # replies to customers
      { nacl = "public", egress = true, num = 110, proto = "tcp", action = "allow", cidr = "0.0.0.0/0", from = 443, to = 443 },     # NAT forwards app HTTPS calls
      { nacl = "public", egress = true, num = 120, proto = "-1", action = "allow", cidr = var.vpc_cidr, from = 0, to = 0 },         # ALB -> app targets, NAT replies to app
    ],
    # ---------------- APP (ECS tasks) ----------------
    [for i, c in local.public_cidrs : { nacl = "app", egress = false, num = 100 + i, proto = "tcp", action = "allow", cidr = c, from = var.app_port, to = var.app_port }],
    [{ nacl = "app", egress = false, num = 200, proto = "tcp", action = "allow", cidr = "0.0.0.0/0", from = 1024, to = 65535 }], # replies: internet via NAT, data tier, endpoints
    [{ nacl = "app", egress = true, num = 100, proto = "tcp", action = "allow", cidr = "0.0.0.0/0", from = 443, to = 443 }],     # HTTPS out (NAT, endpoints)
    flatten([for p, port in var.data_ports : [for i, c in local.data_cidrs :
      { nacl = "app", egress = true, num = 110 + p * 10 + i, proto = "tcp", action = "allow", cidr = c, from = port, to = port }
    ]]),
    [for i, c in local.public_cidrs : { nacl = "app", egress = true, num = 200 + i, proto = "tcp", action = "allow", cidr = c, from = 1024, to = 65535 }], # replies to the ALB
    # ---------------- DATA (Aurora, ElastiCache) ----------------
    flatten([for p, port in var.data_ports : [for i, c in local.app_cidrs :
      { nacl = "data", egress = false, num = 100 + p * 10 + i, proto = "tcp", action = "allow", cidr = c, from = port, to = port }
    ]]),
    [for i, c in local.app_cidrs : { nacl = "data", egress = true, num = 100 + i, proto = "tcp", action = "allow", cidr = c, from = 1024, to = 65535 }], # replies to the app tier only
  )
}

resource "aws_subnet" "this" {
  for_each          = { for s in local.subnet_list : s.key => s }
  vpc_id            = aws_vpc.this.id
  availability_zone = each.value.az
  cidr_block        = each.value.cidr
  tags              = { Name = "${local.prefix}-${each.key}", Tier = each.value.tier }
}

# A new custom NACL denies everything until rules are added.
resource "aws_network_acl" "tier" {
  for_each = toset(local.tiers)
  vpc_id   = aws_vpc.this.id
  tags     = { Name = "${local.prefix}-${each.key}-nacl", Tier = each.key }
}

resource "aws_network_acl_rule" "this" {
  for_each       = { for r in local.rules : "${r.nacl}-${r.egress ? "out" : "in"}-${r.num}" => r }
  network_acl_id = aws_network_acl.tier[each.value.nacl].id
  egress         = each.value.egress
  rule_number    = each.value.num
  protocol       = each.value.proto
  rule_action    = each.value.action
  cidr_block     = each.value.cidr
  from_port      = each.value.proto == "-1" ? null : each.value.from
  to_port        = each.value.proto == "-1" ? null : each.value.to
}

# Associate AFTER the rules exist, so the subnet is never on an empty (deny-all) NACL.
resource "aws_network_acl_association" "this" {
  for_each       = aws_subnet.this
  network_acl_id = aws_network_acl.tier[each.value.tags.Tier].id
  subnet_id      = each.value.id
  depends_on     = [aws_network_acl_rule.this]
}
