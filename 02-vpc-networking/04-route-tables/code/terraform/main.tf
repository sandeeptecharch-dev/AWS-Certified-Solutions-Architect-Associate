# ShopFast routing: one public route table, one app route table PER AZ,
# one data route table, and a main route table kept at "local only".
# Free by default. enable_nat_gateway = true adds one NAT per AZ (costs money).

locals {
  az_keys = { for i, az in var.azs : substr(az, -1, 1) => { az = az, i = i } } # "a" => {...}
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-igw" }
}

# ---------- Subnets ----------
resource "aws_subnet" "public" {
  for_each          = local.az_keys
  vpc_id            = aws_vpc.this.id
  availability_zone = each.value.az
  cidr_block        = var.public_cidrs[each.value.i]
  tags              = { Name = "${var.name}-public-${each.key}", Tier = "public" }
}

resource "aws_subnet" "app" {
  for_each          = local.az_keys
  vpc_id            = aws_vpc.this.id
  availability_zone = each.value.az
  cidr_block        = var.app_cidrs[each.value.i]
  tags              = { Name = "${var.name}-app-${each.key}", Tier = "app" }
}

resource "aws_subnet" "data" {
  for_each          = local.az_keys
  vpc_id            = aws_vpc.this.id
  availability_zone = each.value.az
  cidr_block        = var.data_cidrs[each.value.i]
  tags              = { Name = "${var.name}-data-${each.key}", Tier = "data" }
}

resource "aws_subnet" "payments" {
  for_each          = { for k, v in local.az_keys : k => v if v.i < length(var.payments_cidrs) }
  vpc_id            = aws_vpc.this.id
  availability_zone = each.value.az
  cidr_block        = var.payments_cidrs[each.value.i]
  tags              = { Name = "payments-${each.key}", Tier = "app" }
}

# ---------- Main route table: take ownership and keep it local-only ----------
# Any subnet someone forgets to associate lands here and gets NO internet (fails closed).
resource "aws_default_route_table" "main" {
  default_route_table_id = aws_vpc.this.default_route_table_id
  route                  = [] # only the implicit local route
  tags                   = { Name = "${var.name}-rt-main-DO-NOT-USE" }
}

# ---------- Public: local + 0.0.0.0/0 -> IGW ----------
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-rt-public" }
}

resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "public" {
  for_each       = aws_subnet.public
  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

# ---------- Optional NAT per AZ (COSTS MONEY) ----------
resource "aws_eip" "nat" {
  for_each = var.enable_nat_gateway ? local.az_keys : {}
  domain   = "vpc"
  tags     = { Name = "${var.name}-nat-eip-${each.key}" }
}

resource "aws_nat_gateway" "this" {
  for_each      = var.enable_nat_gateway ? local.az_keys : {}
  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.public[each.key].id
  tags          = { Name = "${var.name}-nat-${each.key}" }

  depends_on = [aws_internet_gateway.this]
}

# ---------- App: one route table per AZ, default route to the NAT in the SAME AZ ----------
resource "aws_route_table" "app" {
  for_each = local.az_keys
  vpc_id   = aws_vpc.this.id
  tags     = { Name = "${var.name}-rt-app-${each.key}" }
}

resource "aws_route" "app_nat" {
  for_each               = var.enable_nat_gateway ? local.az_keys : {}
  route_table_id         = aws_route_table.app[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this[each.key].id
}

resource "aws_route_table_association" "app" {
  for_each       = aws_subnet.app
  subnet_id      = each.value.id
  route_table_id = aws_route_table.app[each.key].id
}

resource "aws_route_table_association" "payments" {
  for_each       = aws_subnet.payments
  subnet_id      = each.value.id
  route_table_id = aws_route_table.app[each.key].id
}

# ---------- Data: local only, no internet at all ----------
resource "aws_route_table" "data" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-rt-data" }
}

resource "aws_route_table_association" "data" {
  for_each       = aws_subnet.data
  subnet_id      = each.value.id
  route_table_id = aws_route_table.data.id
}

# ---------- Free S3 gateway endpoint: adds "pl-s3 -> vpce" to app + data tables ----------
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = concat([for rt in aws_route_table.app : rt.id], [aws_route_table.data.id])
  tags              = { Name = "${var.name}-vpce-s3" }
}
