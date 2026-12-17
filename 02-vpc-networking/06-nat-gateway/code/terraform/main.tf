# ShopFast NAT gateway: private app subnets get outbound-only internet.
#   nat_mode = single | per_az | regional | none   (see variables.tf)
# 💰 Every NAT mode except "none" COSTS MONEY by the hour. Run `terraform destroy` after the lab.

locals {
  # "a" => { name = "ap-south-1a", index = 0 }, ...
  azs      = { for i, az in var.azs : substr(az, -1, 1) => { name = az, index = i } }
  first_az = substr(var.azs[0], -1, 1)
  is_zonal = contains(["single", "per_az"], var.nat_mode)
  nat_azs  = var.nat_mode == "per_az" ? local.azs : var.nat_mode == "single" ? { (local.first_az) = local.azs[local.first_az] } : {}
  # Which NAT each AZ's app route table uses
  nat_for_az = {
    for k, v in local.azs : k => (
      var.nat_mode == "regional" ? try(aws_nat_gateway.regional[0].id, null) :
      var.nat_mode == "per_az" ? try(aws_nat_gateway.zonal[k].id, null) :
      var.nat_mode == "single" ? try(aws_nat_gateway.zonal[local.first_az].id, null) : null
    )
  }
}

# ---------------------------------------------------------------- VPC + Internet Gateway
resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
}

# Every public NAT (zonal or regional) leaves the VPC through the IGW
resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-igw" }
}

# ---------------------------------------------------------------- Dedicated NAT subnets (zonal only)
# A small /26 per AZ just for NAT gateways, separate from the ALB/web subnets.
# 10.0.3.0/26 (a), 10.0.3.64/26 (b), 10.0.3.128/26 (c)
resource "aws_subnet" "nat_public" {
  for_each                = local.is_zonal ? local.azs : {}
  vpc_id                  = aws_vpc.this.id
  availability_zone       = each.value.name
  cidr_block              = cidrsubnet(cidrsubnet(var.vpc_cidr, 8, 3), 2, each.value.index)
  map_public_ip_on_launch = false
  tags                    = { Name = "${var.name}-nat-public-${each.key}", Tier = "nat-public" }
}

resource "aws_route_table" "nat_public" {
  count  = local.is_zonal ? 1 : 0
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-rt-nat-public" }
}

# The route that lets a zonal NAT reach the internet
resource "aws_route" "nat_public_internet" {
  count                  = local.is_zonal ? 1 : 0
  route_table_id         = aws_route_table.nat_public[0].id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "nat_public" {
  for_each       = aws_subnet.nat_public
  subnet_id      = each.value.id
  route_table_id = aws_route_table.nat_public[0].id
}

# ---------------------------------------------------------------- NAT gateways
# Static public IPs: payment partners allow-list these. Deleting a NAT does NOT release them.
resource "aws_eip" "nat" {
  for_each   = local.nat_azs
  domain     = "vpc"
  tags       = { Name = "${var.name}-nat-eip-${each.key}" }
  depends_on = [aws_internet_gateway.this]
}

resource "aws_nat_gateway" "zonal" {
  for_each          = local.nat_azs
  connectivity_type = "public"
  allocation_id     = aws_eip.nat[each.key].id
  subnet_id         = aws_subnet.nat_public[each.key].id
  tags              = { Name = "${var.name}-nat-${each.key}" }
  depends_on        = [aws_route.nat_public_internet]
}

# Regional NAT (automatic mode): AWS picks AZs and IPs, creates its own route table to the IGW.
# For fixed partner-allow-listed IPs per AZ, use manual mode with availability_zone_address blocks.
resource "aws_nat_gateway" "regional" {
  count             = var.nat_mode == "regional" ? 1 : 0
  vpc_id            = aws_vpc.this.id
  availability_mode = "regional"
  connectivity_type = "public"
  tags              = { Name = "${var.name}-nat-regional" }
  depends_on        = [aws_internet_gateway.this]
}

# ---------------------------------------------------------------- Private app subnets, one route table per AZ
# 10.0.16.0/20 (a), 10.0.32.0/20 (b), 10.0.48.0/20 (c)
resource "aws_subnet" "app" {
  for_each          = local.azs
  vpc_id            = aws_vpc.this.id
  availability_zone = each.value.name
  cidr_block        = cidrsubnet(var.vpc_cidr, 4, each.value.index + 1)
  tags              = { Name = "${var.name}-app-${each.key}", Tier = "app" }
}

resource "aws_route_table" "app" {
  for_each = local.azs
  vpc_id   = aws_vpc.this.id
  tags     = { Name = "${var.name}-rt-app-${each.key}" }
}

resource "aws_route_table_association" "app" {
  for_each       = local.azs
  subnet_id      = aws_subnet.app[each.key].id
  route_table_id = aws_route_table.app[each.key].id
}

# The NAT route: per_az -> own AZ's NAT, single -> first AZ's NAT, regional -> the one regional NAT
resource "aws_route" "app_default" {
  for_each               = var.nat_mode == "none" ? {} : local.azs
  route_table_id         = aws_route_table.app[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = local.nat_for_az[each.key]
}

# ---------------------------------------------------------------- Free gateway endpoints (skip the NAT bill)
resource "aws_vpc_endpoint" "gateway" {
  for_each          = var.enable_gateway_endpoints ? toset(["s3", "dynamodb"]) : toset([])
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${var.region}.${each.key}"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [for rt in aws_route_table.app : rt.id]
  tags              = { Name = "${var.name}-vpce-${each.key}" }
}

# ---------------------------------------------------------------- Alarms (one set per NAT)
locals {
  all_nat_ids = concat([for n in aws_nat_gateway.zonal : n.id], [for n in aws_nat_gateway.regional : n.id])
}

resource "aws_cloudwatch_metric_alarm" "port_allocation" {
  count               = length(local.all_nat_ids)
  alarm_name          = "${var.name}-nat-${count.index}-ErrorPortAllocation"
  alarm_description   = "NAT ran out of source ports (55k connections per IP per destination). Add IPs or spread traffic."
  namespace           = "AWS/NATGateway"
  metric_name         = "ErrorPortAllocation"
  dimensions          = { NatGatewayId = local.all_nat_ids[count.index] }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_sns_topic_arn == "" ? [] : [var.alarm_sns_topic_arn]
}

# ---------------------------------------------------------------- Optional test instances (COST MONEY)
# One per app subnet. No inbound rules, no SSH keys: use SSM Run Command / Session Manager.
resource "aws_security_group" "test" {
  count       = var.create_test_instances ? 1 : 0
  name        = "${var.name}-nat-test-sg"
  description = "NAT test instances: no inbound, limited outbound"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.name}-nat-test-sg" }
}

# Least-privilege egress: HTTPS + HTTP (package repos) + ICMP (the ping test). NAT is not a firewall; the SG is.
resource "aws_vpc_security_group_egress_rule" "test" {
  for_each = var.create_test_instances ? {
    https = { proto = "tcp", from = 443, to = 443 }
    http  = { proto = "tcp", from = 80, to = 80 }
    icmp  = { proto = "icmp", from = -1, to = -1 }
  } : {}
  security_group_id = aws_security_group.test[0].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = each.value.proto
  from_port         = each.value.from
  to_port           = each.value.to
  description       = "Outbound ${each.key}"
}

resource "aws_iam_role" "ssm" {
  count = var.create_test_instances ? 1 : 0
  name  = "${var.name}-nat-test-ssm"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ec2.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  count      = var.create_test_instances ? 1 : 0
  role       = aws_iam_role.ssm[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ssm" {
  count = var.create_test_instances ? 1 : 0
  name  = "${var.name}-nat-test-ssm"
  role  = aws_iam_role.ssm[0].name
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_instance" "test" {
  for_each               = var.create_test_instances ? local.azs : {}
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.app[each.key].id
  vpc_security_group_ids = [aws_security_group.test[0].id]
  iam_instance_profile   = aws_iam_instance_profile.ssm[0].name

  metadata_options {
    http_tokens = "required" # IMDSv2 only
  }

  root_block_device {
    encrypted = true
  }

  tags       = { Name = "${var.name}-nat-test-${each.key}" }
  depends_on = [aws_route.app_default]
}
