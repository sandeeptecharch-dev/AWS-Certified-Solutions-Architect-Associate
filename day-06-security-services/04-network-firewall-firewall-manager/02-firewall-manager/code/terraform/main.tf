# ShopFast Firewall Manager policies, applied from the Firewall Manager admin (security) account.
#
#   Policy 1: SG audit          → "no SSH/RDP/database port open to the world" in every account
#   Policy 2: Network Firewall  → a firewall in every tagged VPC of the chosen OUs (💰💰 off by default)
#
# Before you apply (see ../cli/fms-prereq-check.sh):
#   Organizations with all features · this account is the Firewall Manager admin
#   AWS Config recording continuously in every member account · RAM sharing with the organization

locals {
  name = "${var.project}-${var.environment}"

  # One entry per port and per address family.
  world_rules = merge([
    for label, port in var.blocked_world_ports : {
      "${label}-v4" = { port = port, v4 = "0.0.0.0/0", v6 = null }
      "${label}-v6" = { port = port, v4 = null, v6 = "::/0" }
    }
  ]...)
}

# ------------------------------------------------------------------ Policy 1: security group audit

# An example of what is FORBIDDEN. Never attach this group to a resource.
resource "aws_security_group" "forbidden_example" {
  #checkov:skip=CKV2_AWS_5:Example group for the Firewall Manager audit, it must stay unattached
  count       = var.enable_sg_audit ? 1 : 0
  name        = "${local.name}-fms-forbidden-example"
  description = "DO NOT ATTACH. Firewall Manager compares other groups with these rules"
  vpc_id      = var.audit_sg_vpc_id
  tags        = { Name = "${local.name}-fms-forbidden-example" }
}

resource "aws_vpc_security_group_ingress_rule" "forbidden" {
  for_each          = var.enable_sg_audit ? local.world_rules : {}
  security_group_id = aws_security_group.forbidden_example[0].id
  description       = "Forbidden: ${each.key}"
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
  cidr_ipv4         = each.value.v4
  cidr_ipv6         = each.value.v6
}

resource "aws_fms_policy" "sg_audit" {
  count                 = var.enable_sg_audit ? 1 : 0
  name                  = "${local.name}-sg-no-world-admin-ports"
  description           = "No SSH, RDP or database port open to the internet"
  resource_type         = "AWS::EC2::SecurityGroup"
  exclude_resource_tags = false
  remediation_enabled   = var.remediate

  # Deleting this policy must not touch the member accounts' security groups.
  delete_all_policy_resources = false

  include_map {
    orgunit = var.sg_audit_ou_ids
  }

  security_service_policy_data {
    type = "SECURITY_GROUPS_CONTENT_AUDIT"
    managed_service_data = jsonencode({
      type                = "SECURITY_GROUPS_CONTENT_AUDIT"
      securityGroups      = [{ id = aws_security_group.forbidden_example[0].id }]
      securityGroupAction = { type = "DENY" } # DENY: no rule may match the example group
    })
  }

  depends_on = [aws_vpc_security_group_ingress_rule.forbidden]
}

# ------------------------------------------------------------------ Policy 2: Network Firewall everywhere

# Firewall Manager shares this rule group with the member accounts through AWS RAM.
resource "aws_networkfirewall_rule_group" "org_egress_domains" {
  count       = var.enable_network_firewall ? 1 : 0
  name        = "${local.name}-org-egress-domains"
  description = "Organization-wide HTTPS allow list"
  type        = "STATEFUL"
  capacity    = 500

  rule_group {
    rule_variables {
      ip_sets {
        key = "HOME_NET"
        ip_set {
          definition = var.home_net_cidrs
        }
      }
    }
    rules_source {
      rules_source_list {
        generated_rules_type = "ALLOWLIST"
        target_types         = ["TLS_SNI"]
        targets              = var.allowed_domains
      }
    }
    stateful_rule_options {
      rule_order = "STRICT_ORDER"
    }
  }
}

resource "aws_fms_policy" "network_firewall" {
  count                 = var.enable_network_firewall ? 1 : 0
  name                  = "${local.name}-network-firewall-distributed"
  description           = "One firewall per VPC tagged InternetFacing=true"
  resource_type         = "AWS::EC2::VPC"
  exclude_resource_tags = false # false = the tags below INCLUDE resources
  resource_tags         = { InternetFacing = "true" }
  remediation_enabled   = var.remediate

  # When a VPC leaves the scope or the policy is deleted, remove the firewalls too.
  # Otherwise they stay behind and keep billing.
  delete_unused_fm_managed_resources = true
  delete_all_policy_resources        = true

  include_map {
    orgunit = var.network_firewall_ou_ids
  }

  security_service_policy_data {
    type = "NETWORK_FIREWALL"
    managed_service_data = jsonencode({
      type                                           = "NETWORK_FIREWALL"
      networkFirewallStatelessRuleGroupReferences    = []
      networkFirewallStatelessDefaultActions         = ["aws:forward_to_sfe"]
      networkFirewallStatelessFragmentDefaultActions = ["aws:forward_to_sfe"]
      networkFirewallStatelessCustomActions          = []
      networkFirewallStatefulRuleGroupReferences = [{
        resourceARN = aws_networkfirewall_rule_group.org_egress_domains[0].arn
        priority    = 300
      }]
      # The app-layer defaults from 11.4.1 are safer for large TLS handshakes. Firewall Manager's API
      # reference does not list which defaults it accepts, so this uses the older, widely used pair.
      networkFirewallStatefulEngineOptions  = { ruleOrder = "STRICT_ORDER" }
      networkFirewallStatefulDefaultActions = ["aws:drop_established", "aws:alert_established"]
      networkFirewallOrchestrationConfig = {
        singleFirewallEndpointPerVPC = false # false = one endpoint per AZ (💰 each one bills)
        allowedIPV4CidrList          = var.firewall_subnet_cidrs
        # MONITOR reports routes that bypass the firewall. It does NOT write routes for you.
        # Once on, it cannot be turned off for this policy.
        routeManagementAction      = "MONITOR"
        routeManagementTargetTypes = ["InternetGateway"]
      }
    })
  }
}
