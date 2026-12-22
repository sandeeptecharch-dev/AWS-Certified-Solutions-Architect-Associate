# ShopFast Systems Manager baseline
#   1. IAM role + instance profile so EC2 becomes a "managed node" (or DHMC for every instance)
#   2. Session Manager preferences: encrypted, logged, idle timeout  -> no SSH, no bastion, no port 22
#   3. Parameter Store hierarchy for orders-api settings (String + SecureString)
#   4. Patch Manager: baseline, patch group, Sunday 02:00 IST maintenance window, 25% at a time
#   5. State Manager: inventory every 30 minutes, SSM Agent update weekly
#   6. Optional lab instance: t3.micro, no key pair, no inbound rules, IMDSv2 only
# 💰 Everything here is free on EC2 except: CloudWatch Logs for session transcripts (cents),
#    the optional lab instance (~$0.0112/hour) and advanced parameters (not used: $0.05/month each).

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  name        = "${var.project}-${var.environment}"
  param_path  = "/${var.project}/${var.environment}/${var.service_name}"
  use_cmk     = var.kms_key_arn != ""
  partition   = data.aws_partition.current.partition
  account_id  = data.aws_caller_identity.current.account_id
  ssm_managed = "arn:${local.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# ---------------------------------------------------------------------------
# 1a. Instance role: the "ID card" the SSM Agent shows to Systems Manager
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "ec2_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ssm_instance" {
  name               = "${local.name}-ssm-instance"
  assume_role_policy = data.aws_iam_policy_document.ec2_trust.json
  description        = "EC2 managed by Systems Manager (Session Manager, Run Command, Patch Manager)"
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.ssm_instance.name
  policy_arn = local.ssm_managed
}

# Session transcripts go to an encrypted log group: the instance needs to write there and use the key.
data "aws_iam_policy_document" "session_logging" {
  statement {
    sid       = "WriteSessionLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams", "logs:DescribeLogGroups"]
    resources = ["*"] # DescribeLogGroups needs "*"; writes are limited by the log group's own KMS key
  }
  dynamic "statement" {
    for_each = local.use_cmk ? [1] : []
    content {
      sid       = "UseSessionKey"
      actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
      resources = [var.kms_key_arn]
    }
  }
}

resource "aws_iam_role_policy" "session_logging" {
  name   = "session-logging"
  role   = aws_iam_role.ssm_instance.id
  policy = data.aws_iam_policy_document.session_logging.json
}

# The app on the instance reads ONLY its own parameter path.
data "aws_iam_policy_document" "read_params" {
  statement {
    sid       = "ReadOwnParameters"
    actions   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
    resources = ["arn:${local.partition}:ssm:${var.region}:${local.account_id}:parameter${local.param_path}/*"]
  }
  dynamic "statement" {
    for_each = local.use_cmk ? [1] : []
    content {
      sid       = "DecryptSecureStrings"
      actions   = ["kms:Decrypt"]
      resources = [var.kms_key_arn]
      condition {
        test     = "StringEquals"
        variable = "kms:ViaService"
        values   = ["ssm.${var.region}.amazonaws.com"]
      }
    }
  }
}

resource "aws_iam_role_policy" "read_params" {
  name   = "read-${var.service_name}-parameters"
  role   = aws_iam_role.ssm_instance.id
  policy = data.aws_iam_policy_document.read_params.json
}

resource "aws_iam_instance_profile" "ssm_instance" {
  name = aws_iam_role.ssm_instance.name
  role = aws_iam_role.ssm_instance.name
}

# ---------------------------------------------------------------------------
# 1b. Optional: Default Host Management Configuration (DHMC)
#     Systems Manager uses this role for EVERY EC2 instance in the Region (IMDSv2 required),
#     so a forgotten instance profile no longer means "unmanaged server".
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "ssm_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ssm.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "dhmc" {
  count              = var.enable_default_host_management ? 1 : 0
  name               = "${local.name}-ssm-dhmc"
  path               = "/service-role/"
  assume_role_policy = data.aws_iam_policy_document.ssm_trust.json
}

resource "aws_iam_role_policy_attachment" "dhmc" {
  count      = var.enable_default_host_management ? 1 : 0
  role       = aws_iam_role.dhmc[0].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/AmazonSSMManagedEC2InstanceDefaultPolicy"
}

resource "aws_ssm_service_setting" "dhmc" {
  count         = var.enable_default_host_management ? 1 : 0
  setting_id    = "arn:${local.partition}:ssm:${var.region}:${local.account_id}:servicesetting/ssm/managed-instance/default-ec2-instance-management-role"
  setting_value = "service-role/${aws_iam_role.dhmc[0].name}" # role name WITH its path
}

# ---------------------------------------------------------------------------
# 2. Session Manager preferences (one per account per Region)
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "sessions" {
  name              = "/${var.project}/${var.environment}/ssm-sessions"
  retention_in_days = var.session_log_retention_days
  kms_key_id        = local.use_cmk ? var.kms_key_arn : null
}

resource "aws_ssm_document" "session_preferences" {
  count           = var.manage_session_preferences ? 1 : 0
  name            = "SSM-SessionManagerRunShell" # this exact name = the account's Session Manager settings
  document_type   = "Session"
  document_format = "JSON"
  content = jsonencode({
    schemaVersion = "1.0"
    description   = "ShopFast Session Manager preferences: logged, encrypted, time-limited"
    sessionType   = "Standard_Stream"
    inputs = {
      cloudWatchLogGroupName      = aws_cloudwatch_log_group.sessions.name
      cloudWatchEncryptionEnabled = local.use_cmk
      cloudWatchStreamingEnabled  = true # stream every keystroke's output, not just at session end
      s3BucketName                = ""
      kmsKeyId                    = local.use_cmk ? var.kms_key_arn : "" # encrypts the session channel itself
      idleSessionTimeout          = tostring(var.session_idle_timeout_minutes)
      maxSessionDuration          = "60"
      runAsEnabled                = false
      runAsDefaultUser            = ""
      shellProfile = {
        linux   = "cd ~ && echo \"ShopFast ${var.environment}: this session is recorded\""
        windows = ""
      }
    }
  })
}

# ---------------------------------------------------------------------------
# 3. Parameter Store: /shopfast/<env>/orders-api/*
# ---------------------------------------------------------------------------
resource "aws_ssm_parameter" "log_level" {
  name        = "${local.param_path}/LOG_LEVEL"
  description = "orders-api log level (change without a redeploy)"
  type        = "String"
  tier        = "Standard" # free, 4 KB, 10,000 per account per Region
  value       = "INFO"
}

resource "aws_ssm_parameter" "feature_flags" {
  name        = "${local.param_path}/FEATURE_FLAGS"
  description = "Comma-separated feature flags"
  type        = "StringList"
  value       = "upi-autopay,one-click-reorder"
}

resource "aws_ssm_parameter" "payment_api_key" {
  name        = "${local.param_path}/PAYMENT_API_KEY"
  description = "Payment gateway API key. Real value is set with the CLI, never in Terraform."
  type        = "SecureString"
  key_id      = local.use_cmk ? var.kms_key_arn : null # null = AWS managed aws/ssm key
  value       = "CHANGE_ME_WITH_CLI"

  lifecycle {
    ignore_changes = [value] # the real key is written by: aws ssm put-parameter --overwrite
  }
}

# ---------------------------------------------------------------------------
# 4. Patch Manager
# ---------------------------------------------------------------------------
resource "aws_ssm_patch_baseline" "al2023" {
  name             = "${local.name}-al2023-security"
  description      = "Security patches: Critical/Important after ${var.patch_approve_after_days} days"
  operating_system = "AMAZON_LINUX_2023"

  approval_rule {
    approve_after_days = var.patch_approve_after_days
    compliance_level   = "CRITICAL" # missing patches show as CRITICAL non-compliance

    patch_filter {
      key    = "CLASSIFICATION"
      values = ["Security"]
    }
    patch_filter {
      key    = "SEVERITY"
      values = ["Critical", "Important"]
    }
  }
}

resource "aws_ssm_patch_group" "al2023" {
  baseline_id = aws_ssm_patch_baseline.al2023.id
  patch_group = var.patch_group
}

resource "aws_ssm_maintenance_window" "patching" {
  name              = "${local.name}-patching"
  description       = "Weekly patching at the quietest hour for ShopFast"
  schedule          = var.maintenance_window_cron
  schedule_timezone = var.maintenance_window_timezone
  duration          = 3 # hours
  cutoff            = 1 # stop starting new tasks 1 hour before the end
}

resource "aws_ssm_maintenance_window_target" "patch_group" {
  window_id     = aws_ssm_maintenance_window.patching.id
  name          = "patch-group-${var.patch_group}"
  resource_type = "INSTANCE"

  targets {
    key    = "tag:Patch Group"
    values = [var.patch_group]
  }
}

resource "aws_ssm_maintenance_window_task" "install_patches" {
  window_id       = aws_ssm_maintenance_window.patching.id
  name            = "install-security-patches"
  task_type       = "RUN_COMMAND"
  task_arn        = "AWS-RunPatchBaseline"
  priority        = 1
  max_concurrency = "25%" # never patch more than a quarter of the fleet at once
  max_errors      = "10%" # stop if 1 in 10 fails: something is wrong with the patch

  targets {
    key    = "WindowTargetIds"
    values = [aws_ssm_maintenance_window_target.patch_group.id]
  }

  task_invocation_parameters {
    run_command_parameters {
      timeout_seconds = 3600
      cloudwatch_config {
        cloudwatch_log_group_name = aws_cloudwatch_log_group.sessions.name
        cloudwatch_output_enabled = true
      }
      parameter {
        name   = "Operation"
        values = ["Install"]
      }
      parameter {
        name   = "RebootOption"
        values = ["RebootIfNeeded"]
      }
    }
  }
}

# ---------------------------------------------------------------------------
# 5. State Manager: keep the fleet in a known state
# ---------------------------------------------------------------------------
resource "aws_ssm_association" "inventory" {
  name                = "AWS-GatherSoftwareInventory"
  association_name    = "${local.name}-inventory"
  schedule_expression = "rate(30 minutes)"

  targets {
    key    = "InstanceIds"
    values = ["*"] # every managed node in this Region
  }
}

resource "aws_ssm_association" "update_agent" {
  name                = "AWS-UpdateSSMAgent"
  association_name    = "${local.name}-update-ssm-agent"
  schedule_expression = "cron(0 3 ? * SUN *)" # UTC: Sunday 08:30 IST, after patching
  max_concurrency     = "25%"
  max_errors          = "10%"

  targets {
    key    = "tag:Patch Group"
    values = [var.patch_group]
  }
}

# ---------------------------------------------------------------------------
# 6. Optional lab instance: proves "no key pair + no inbound rule" still gives a shell
# ---------------------------------------------------------------------------
data "aws_ssm_parameter" "al2023_ami" {
  count = var.create_lab_instance ? 1 : 0
  name  = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64" # public parameter
}

data "aws_subnet" "lab" {
  count = var.create_lab_instance ? 1 : 0
  id    = var.lab_subnet_id
}

resource "aws_security_group" "lab" {
  count       = var.create_lab_instance ? 1 : 0
  name        = "${local.name}-ssm-lab"
  description = "No inbound rules at all. Outbound HTTPS only (SSM endpoints, package repos)."
  vpc_id      = data.aws_subnet.lab[0].vpc_id

  egress {
    description = "HTTPS to SSM, ssmmessages, ec2messages and dnf repos"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${local.name}-ssm-lab" }
}

resource "aws_instance" "lab" {
  count                  = var.create_lab_instance ? 1 : 0
  ami                    = data.aws_ssm_parameter.al2023_ami[0].value
  instance_type          = var.lab_instance_type
  subnet_id              = var.lab_subnet_id
  vpc_security_group_ids = [aws_security_group.lab[0].id]
  iam_instance_profile   = aws_iam_instance_profile.ssm_instance.name
  # No key_name on purpose: there is no SSH key to lose or leak.

  metadata_options {
    http_tokens   = "required" # IMDSv2 only (DHMC needs it too)
    http_endpoint = "enabled"
  }

  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 8
  }

  tags = {
    Name          = "${local.name}-ssm-lab"
    "Patch Group" = var.patch_group
  }
}
