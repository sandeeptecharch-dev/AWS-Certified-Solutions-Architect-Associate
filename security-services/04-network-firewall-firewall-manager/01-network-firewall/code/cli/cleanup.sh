#!/usr/bin/env bash
# 🧹 Labs 2 and 3 cleanup (11.4). Safe to run twice. Order matters: instance → routes → firewall → policy → VPC.
# If a step fails, the state file is kept, so you can fix the problem and run it again.
set -uo pipefail
export AWS_PAGER=""
CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab114.env"
TAG="shopfast-lab114"
[ -f "$STATE_FILE" ] || { echo "No state file, nothing to clean."; exit 0; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION
FAILED=0
# try = run it, and remember a failure unless the thing is already gone.
try() {
  local out
  if ! out=$("$@" 2>&1); then
    if grep -qiE 'NotFound|NoSuchEntity|does not exist|not associated' <<<"$out"; then return 0; fi
    echo "   ⚠️  $1 $2 $3: $out"; FAILED=1
  fi
}

if [ -n "${INSTANCE:-}" ]; then
  echo "Terminating the instance"
  try aws ec2 terminate-instances --instance-ids "$INSTANCE"
  aws ec2 wait instance-terminated --instance-ids "$INSTANCE" 2>/dev/null
fi

echo "Removing routes that point at the firewall endpoint"
[ -n "${EDGE_ASSOC:-}" ] && try aws ec2 disassociate-route-table --association-id "$EDGE_ASSOC"
[ -n "${RT_EDGE:-}" ] && try aws ec2 delete-route-table --route-table-id "$RT_EDGE"
[ -n "${RT_APP:-}" ] && try aws ec2 delete-route --route-table-id "$RT_APP" --destination-cidr-block 0.0.0.0/0

if [ -n "${FIREWALL:-}" ]; then
  echo "Deleting the firewall (💰 this stops the meter; it takes several minutes)"
  aws network-firewall update-logging-configuration --firewall-name "$FIREWALL" \
    --logging-configuration '{"LogDestinationConfigs":[]}' >/dev/null 2>&1
  try aws network-firewall delete-firewall --firewall-name "$FIREWALL"
  GONE=no
  for _ in $(seq 1 80); do
    if ERR=$(aws network-firewall describe-firewall --firewall-name "$FIREWALL" 2>&1 >/dev/null); then
      sleep 15
    elif grep -q ResourceNotFound <<<"$ERR"; then
      GONE=yes; break
    else
      echo "   $ERR"; sleep 15
    fi
  done
  [ "$GONE" = yes ] || { echo "💰 The firewall is STILL THERE. Check the console and run this script again."; exit 1; }
fi

echo "Deleting the policy, rule groups and log group"
[ -n "${POLICY:-}" ] && try aws network-firewall delete-firewall-policy --firewall-policy-arn "$POLICY"
sleep 5
[ -n "${RG_DENY:-}" ] && try aws network-firewall delete-rule-group --rule-group-arn "$RG_DENY"
[ -n "${RG_ALLOW:-}" ] && try aws network-firewall delete-rule-group --rule-group-arn "$RG_ALLOW"
[ -n "${LOG_GROUP:-}" ] && try aws logs delete-log-group --log-group-name "$LOG_GROUP"

echo "Deleting the network and the IAM role"
[ -n "${SG:-}" ] && try aws ec2 delete-security-group --group-id "$SG"
[ -n "${SUBNET_APP:-}" ] && try aws ec2 delete-subnet --subnet-id "$SUBNET_APP"
[ -n "${SUBNET_FW:-}" ] && try aws ec2 delete-subnet --subnet-id "$SUBNET_FW"
[ -n "${RT_APP:-}" ] && try aws ec2 delete-route-table --route-table-id "$RT_APP"
[ -n "${RT_FW:-}" ] && try aws ec2 delete-route-table --route-table-id "$RT_FW"
if [ -n "${IGW:-}" ]; then
  try aws ec2 detach-internet-gateway --internet-gateway-id "$IGW" --vpc-id "$VPC"
  try aws ec2 delete-internet-gateway --internet-gateway-id "$IGW"
fi
[ -n "${VPC:-}" ] && try aws ec2 delete-vpc --vpc-id "$VPC"
if [ -n "${ROLE:-}" ]; then
  try aws iam remove-role-from-instance-profile --instance-profile-name "$ROLE" --role-name "$ROLE"
  try aws iam delete-instance-profile --instance-profile-name "$ROLE"
  try aws iam detach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
  try aws iam delete-role --role-name "$ROLE"
fi

if [ "$FAILED" = 1 ]; then
  echo "Some steps failed. State kept: fix the reason above and run ./cleanup.sh again."; exit 1
fi
rm -f "$STATE_FILE" "$CLI_DIR"/.{deny,allow,policy,tests}.json "$CLI_DIR/alerts.json"
echo "Done. Prove it: this must print nothing."
aws network-firewall list-firewalls --query "Firewalls[?contains(FirewallName,'$TAG')].FirewallName" --output text
