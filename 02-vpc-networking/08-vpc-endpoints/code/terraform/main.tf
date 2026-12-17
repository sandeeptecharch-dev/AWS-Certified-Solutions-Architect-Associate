# ShopFast lesson 2.8: a private-only VPC that reaches AWS services through VPC endpoints.
#   - No Internet Gateway, no NAT gateway: the only ways out are endpoints.
#   - Gateway endpoints (FREE): S3 + DynamoDB on every app route table, with least-privilege policies.
#   - Interface endpoints (💰 per hour per AZ + per GB): var.interface_services, private DNS on, SG = 443 from VPC.
#   - "receipts" bucket usable ONLY through this VPC's S3 endpoint (aws:SourceVpce), plus a "blocked"
#     bucket the endpoint policy does not allow, to prove both layers work.
#   - Optional private test instance (SSM, no SSH) and PacketsDropped alarms.

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id

  # One /20 app subnet per AZ: 10.0.16.0/20, 10.0.32.0/20, 10.0.48.0/20 (same plan as lessons 2.3-2.6)
  azs = { for i, az in var.azs : az => cidrsubnet(var.vpc_cidr, 4, i + 1) }

  # Interface endpoint ENIs go into the first N AZs only (cost control for dev/lab)
  endpoint_subnet_ids = [for az in slice(var.azs, 0, var.endpoint_az_count) : aws_subnet.app[az].id]

  receipts_bucket = "${var.name}-receipts-${local.account_id}"
  blocked_bucket  = "${var.name}-blocked-${local.account_id}"
  log_group_name  = "/shopfast/${var.name}/app"
}

# ------------------------------------------------------------------------------------------
# Network: VPC (DNS on, needed for interface endpoint private DNS) + private app subnets
# ------------------------------------------------------------------------------------------
resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
}

resource "aws_subnet" "app" {
  for_each          = local.azs
  vpc_id            = aws_vpc.this.id
  availability_zone = each.key
  cidr_block        = each.value
  tags              = { Name = "${var.name}-app-${substr(each.key, -1, 1)}", Tier = "app" }
}

# One route table per AZ (lesson 2.4). Only the local route + the gateway endpoint routes.
resource "aws_route_table" "app" {
  for_each = local.azs
  vpc_id   = aws_vpc.this.id
  tags     = { Name = "${var.name}-rt-app-${substr(each.key, -1, 1)}" }
}

resource "aws_route_table_association" "app" {
  for_each       = local.azs
  subnet_id      = aws_subnet.app[each.key].id
  route_table_id = aws_route_table.app[each.key].id
}

# ------------------------------------------------------------------------------------------
# Gateway endpoints (FREE): S3 and DynamoDB
# ------------------------------------------------------------------------------------------
# S3 endpoint policy: only ShopFast's buckets + the AWS buckets ECR and SSM need.
data "aws_iam_policy_document" "s3_endpoint" {
  statement {
    sid     = "ShopFastBucketsOnly"
    effect  = "Allow"
    actions = ["s3:GetObject", "s3:PutObject", "s3:ListBucket"]
    resources = [
      "arn:aws:s3:::${local.receipts_bucket}",
      "arn:aws:s3:::${local.receipts_bucket}/*",
    ]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
  }

  statement {
    sid       = "AwsOwnedBucketsForEcrAndSsm"
    effect    = "Allow"
    actions   = ["s3:GetObject"]
    resources = var.extra_s3_object_arns
    principals {
      type        = "*"
      identifiers = ["*"]
    }
  }
}

# DynamoDB endpoint policy: only ShopFast tables in this account (carts, sessions, ...)
data "aws_iam_policy_document" "dynamodb_endpoint" {
  statement {
    sid    = "ShopFastTablesOnly"
    effect = "Allow"
    actions = [
      "dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem",
      "dynamodb:Query", "dynamodb:BatchGetItem", "dynamodb:BatchWriteItem", "dynamodb:DescribeTable",
    ]
    resources = ["arn:aws:dynamodb:${var.region}:${local.account_id}:table/shopfast-*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
  }
}

resource "aws_vpc_endpoint" "gateway" {
  for_each          = toset(["s3", "dynamodb"])
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${var.region}.${each.key}"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [for rt in aws_route_table.app : rt.id] # EVERY app route table, or that AZ has no path
  policy = (each.key == "s3"
    ? data.aws_iam_policy_document.s3_endpoint.json
  : data.aws_iam_policy_document.dynamodb_endpoint.json)
  tags = { Name = "${var.name}-${each.key}-gw" }
}

# ------------------------------------------------------------------------------------------
# Interface endpoints (💰 PrivateLink): one ENI per chosen AZ, private DNS, locked-down SG
# ------------------------------------------------------------------------------------------
resource "aws_security_group" "endpoints" {
  name        = "${var.name}-vpce"
  description = "Interface endpoints: HTTPS from inside the VPC only"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.name}-vpce" }
}

resource "aws_vpc_security_group_ingress_rule" "endpoints_https" {
  security_group_id = aws_security_group.endpoints.id
  description       = "HTTPS from the VPC (app subnets)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = var.vpc_cidr
}

resource "aws_vpc_endpoint" "interface" {
  for_each            = toset(var.interface_services)
  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${var.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = local.endpoint_subnet_ids
  security_group_ids  = [aws_security_group.endpoints.id]
  private_dns_enabled = true # ssm.ap-south-1.amazonaws.com -> private IP of the ENI
  tags                = { Name = "${var.name}-${each.key}" }
}

# ------------------------------------------------------------------------------------------
# Buckets: "receipts" (allowed, VPC-only) and "blocked" (not in the endpoint policy)
# ------------------------------------------------------------------------------------------
resource "aws_s3_bucket" "demo" {
  for_each      = toset([local.receipts_bucket, local.blocked_bucket])
  bucket        = each.key
  force_destroy = var.force_destroy_buckets
  tags          = { Name = each.key }
}

resource "aws_s3_bucket_public_access_block" "demo" {
  for_each                = aws_s3_bucket.demo
  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "demo" {
  for_each = aws_s3_bucket.demo
  bucket   = each.value.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_object" "hello" {
  for_each = aws_s3_bucket.demo
  bucket   = each.value.id
  key      = "hello.txt"
  content  = "Hello from ${each.key}\n"
}

# Receipts bucket: object reads/writes ONLY through this VPC's S3 gateway endpoint, and only over TLS.
# Bucket management (Terraform, admins) is NOT denied, so nobody locks themselves out.
data "aws_iam_policy_document" "receipts_bucket" {
  statement {
    sid       = "DenyObjectAccessOutsideVpce"
    effect    = "Deny"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${aws_s3_bucket.demo[local.receipts_bucket].arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "StringNotEquals"
      variable = "aws:SourceVpce"
      values   = [aws_vpc_endpoint.gateway["s3"].id]
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.demo[local.receipts_bucket].arn, "${aws_s3_bucket.demo[local.receipts_bucket].arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "receipts" {
  bucket     = aws_s3_bucket.demo[local.receipts_bucket].id
  policy     = data.aws_iam_policy_document.receipts_bucket.json
  depends_on = [aws_s3_bucket_public_access_block.demo, aws_s3_object.hello]
}

# ------------------------------------------------------------------------------------------
# CloudWatch Logs group the test instance writes to (through the "logs" interface endpoint)
# ------------------------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "app" {
  name              = local.log_group_name
  retention_in_days = 7
}

# ------------------------------------------------------------------------------------------
# Optional test instance: private IP only, SSM role, egress ONLY to endpoints
# ------------------------------------------------------------------------------------------
data "aws_ssm_parameter" "al2023" {
  count = var.create_test_instance ? 1 : 0
  name  = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

data "aws_iam_policy_document" "ec2_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

# IAM allows BOTH buckets on purpose: the endpoint policy is what blocks the second one.
data "aws_iam_policy_document" "test_instance" {
  statement {
    actions   = ["s3:GetObject", "s3:ListBucket"]
    resources = flatten([for b in aws_s3_bucket.demo : [b.arn, "${b.arn}/*"]])
  }
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.app.arn}:*"]
  }
}

resource "aws_iam_role" "test_instance" {
  count              = var.create_test_instance ? 1 : 0
  name               = "${var.name}-test-instance"
  assume_role_policy = data.aws_iam_policy_document.ec2_trust.json
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  count      = var.create_test_instance ? 1 : 0
  role       = aws_iam_role.test_instance[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "test_instance" {
  count  = var.create_test_instance ? 1 : 0
  name   = "lab28-s3-and-logs"
  role   = aws_iam_role.test_instance[0].id
  policy = data.aws_iam_policy_document.test_instance.json
}

resource "aws_iam_instance_profile" "test_instance" {
  count = var.create_test_instance ? 1 : 0
  name  = "${var.name}-test-instance"
  role  = aws_iam_role.test_instance[0].name
}

# Terraform removes the default "allow all" egress rule, so only the rules below exist.
resource "aws_security_group" "test_instance" {
  count       = var.create_test_instance ? 1 : 0
  name        = "${var.name}-test-instance"
  description = "Test instance: no inbound; egress only to endpoints"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.name}-test-instance" }
}

resource "aws_vpc_security_group_egress_rule" "to_interface_endpoints" {
  count             = var.create_test_instance ? 1 : 0
  security_group_id = aws_security_group.test_instance[0].id
  description       = "HTTPS to interface endpoints"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = var.vpc_cidr
}

resource "aws_vpc_security_group_egress_rule" "to_s3_prefix_list" {
  count             = var.create_test_instance ? 1 : 0
  security_group_id = aws_security_group.test_instance[0].id
  description       = "HTTPS to S3 via the gateway endpoint (managed prefix list)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  prefix_list_id    = aws_vpc_endpoint.gateway["s3"].prefix_list_id
}

resource "aws_vpc_security_group_egress_rule" "dns" {
  count             = var.create_test_instance ? 1 : 0
  security_group_id = aws_security_group.test_instance[0].id
  description       = "DNS to the VPC resolver (Route 53 Resolver at VPC base + 2)"
  ip_protocol       = "udp"
  from_port         = 53
  to_port           = 53
  cidr_ipv4         = var.vpc_cidr
}

resource "aws_instance" "test" {
  count                  = var.create_test_instance ? 1 : 0
  ami                    = data.aws_ssm_parameter.al2023[0].value
  instance_type          = "t3.micro"
  subnet_id              = local.endpoint_subnet_ids[0] # same AZ as the endpoint ENIs: no cross-AZ fee
  vpc_security_group_ids = [aws_security_group.test_instance[0].id]
  iam_instance_profile   = aws_iam_instance_profile.test_instance[0].name

  metadata_options {
    http_tokens = "required" # IMDSv2 only
  }

  root_block_device {
    encrypted   = true
    volume_type = "gp3"
  }

  tags       = { Name = "${var.name}-test" }
  depends_on = [aws_vpc_endpoint.interface, aws_vpc_endpoint.gateway] # agent needs a path on first boot
}

# ------------------------------------------------------------------------------------------
# Optional alarms: dropped packets on an interface endpoint usually mean a SG/NACL problem
# ------------------------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "vpce_packets_dropped" {
  for_each            = var.alarm_sns_topic_arn == null ? {} : aws_vpc_endpoint.interface
  alarm_name          = "${var.name}-vpce-${each.key}-packets-dropped"
  namespace           = "AWS/PrivateLinkEndpoints"
  metric_name         = "PacketsDropped"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 2
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alarm_sns_topic_arn]
  dimensions = {
    "VPC Id"          = aws_vpc.this.id
    "VPC Endpoint Id" = each.value.id
    "Endpoint Type"   = "Interface"
    "Service Name"    = each.value.service_name
  }
}
