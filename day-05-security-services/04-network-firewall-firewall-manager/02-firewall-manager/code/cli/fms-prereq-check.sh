#!/usr/bin/env bash
# Is this organization ready for AWS Firewall Manager? READ-ONLY: it only lists and describes.
# Run it from the Organizations management account or the Firewall Manager admin account.
# 💰 Free. It creates no policy (a policy costs $100 per month per Region).
set -uo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
export AWS_PAGER=""
READY=yes
ok()   { echo "✅ $1"; }
bad()  { echo "❌ $1"; READY=no; }
note() { echo "ℹ️  $1"; }

ACCOUNT=$(aws sts get-caller-identity --query Account --output text) || { echo "Sign in first: aws sso login"; exit 1; }
echo "Account $ACCOUNT, Region $AWS_REGION"

FEATURES=$(aws organizations describe-organization --query Organization.FeatureSet --output text 2>/dev/null)
if [ "$FEATURES" = "ALL" ]; then ok "Organizations: all features enabled"
else bad "Organizations: need an organization with ALL features (found: ${FEATURES:-none})"; fi

# The Firewall Manager admin API answers from us-east-1.
ADMIN=$(aws fms get-admin-account --region us-east-1 --query AdminAccount --output text 2>/dev/null)
if [ -z "$ADMIN" ] || [ "$ADMIN" = "None" ]; then
  bad "Firewall Manager admin: not set, or not visible from this account"
elif [ "$ADMIN" = "$ACCOUNT" ]; then ok "Firewall Manager admin: this account"
else note "Firewall Manager admin is $ADMIN. Create policies from that account."; fi

RECORDING=$(aws configservice describe-configuration-recorder-status \
  --query 'ConfigurationRecordersStatus[?recording].name | [0]' --output text 2>/dev/null)
if [ -n "$RECORDING" ] && [ "$RECORDING" != "None" ]; then
  ok "AWS Config: recording here ($RECORDING)"
  FREQ=$(aws configservice describe-configuration-recorders \
    --query 'ConfigurationRecorders[0].recordingMode.recordingFrequency' --output text 2>/dev/null)
  if [ "$FREQ" = "DAILY" ]; then bad "AWS Config: frequency is DAILY, Firewall Manager needs CONTINUOUS"; fi
else bad "AWS Config: not recording in $AWS_REGION"; fi
note "AWS Config must ALSO record in every member account and Region you want to protect."

RAM=$(aws organizations list-aws-service-access-for-organization \
  --query "EnabledServicePrincipals[?ServicePrincipal=='ram.amazonaws.com'] | length(@)" --output text 2>/dev/null)
if [ "$RAM" = "1" ]; then ok "RAM: sharing with the organization is on"
else bad "RAM: turn on sharing with AWS Organizations (needed for Network Firewall and DNS Firewall policies)"; fi

echo
if [ "$READY" = yes ]; then echo "Ready. Remember: 💰 \$100 per policy per Region per month."
else echo "Not ready. Fix the ❌ lines first."; exit 1; fi
