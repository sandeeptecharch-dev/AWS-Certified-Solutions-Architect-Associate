# ShopFast Internet Gateway: the 4 keys for internet access.
#   Key 1: IGW attached      -> aws_internet_gateway
#   Key 2: route to the IGW  -> aws_route.public_internet
#   Key 3: public IP / EIP   -> var.assign_public_ip / var.attach_elastic_ip
#   Key 4: SG allows traffic -> aws_security_group.web
# Free unless create_web_server = true.

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
}

# Key 1: create + attach in one resource (one IGW per VPC)
resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-igw" }
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.this.id
  availability_zone       = var.az
  cidr_block              = var.public_subnet_cidr
  map_public_ip_on_launch = false # public IPs are given on purpose, per resource
  tags                    = { Name = "${var.name}-public-${substr(var.az, -1, 1)}", Tier = "public" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-rt-public" }
}

# Key 2: the one route that makes the subnet public
resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# Key 4: HTTP in from the allowed CIDRs; no SSH (use SSM Session Manager instead)
resource "aws_security_group" "web" {
  name        = "${var.name}-landing-sg"
  description = "Campaign landing page: HTTP in, all out"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.name}-landing-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "http" {
  for_each          = toset(var.allowed_http_cidrs)
  security_group_id = aws_security_group.web.id
  cidr_ipv4         = each.value
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
  description       = "HTTP from ${each.value}"
}

resource "aws_vpc_security_group_egress_rule" "all_out" {
  security_group_id = aws_security_group.web.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "Outbound for package installs"
}

# Latest Amazon Linux 2023 AMI, looked up from the public SSM parameter
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# The campaign landing page (COSTS MONEY while running)
resource "aws_instance" "landing" {
  count = var.create_web_server ? 1 : 0

  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.web.id]
  associate_public_ip_address = var.assign_public_ip # Key 3

  metadata_options {
    http_tokens = "required" # IMDSv2 only
  }

  root_block_device {
    encrypted = true
  }

  user_data = <<-EOT
    #!/bin/bash
    dnf install -y nginx
    echo '<h1>ShopFast Diwali Sale</h1>' > /usr/share/nginx/html/index.html
    systemctl enable --now nginx
  EOT

  tags = { Name = "${var.name}-landing" }

  depends_on = [aws_route.public_internet]
}

# Key 3, the fix: a static Elastic IP mapped by the IGW to the instance's private IP
resource "aws_eip" "web" {
  count    = var.create_web_server && var.attach_elastic_ip ? 1 : 0
  domain   = "vpc"
  instance = aws_instance.landing[0].id
  tags     = { Name = "${var.name}-landing-eip" }

  depends_on = [aws_internet_gateway.this]
}
