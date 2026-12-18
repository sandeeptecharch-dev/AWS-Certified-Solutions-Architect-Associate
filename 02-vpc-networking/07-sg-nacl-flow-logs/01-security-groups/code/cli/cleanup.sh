#!/usr/bin/env bash
# 🧹 Deletes EVERYTHING created by the 2.7 labs (Lab 1 base + Lab 2 NACL + Lab 3 flow logs and alarm),
# using the IDs in .lab27.env. Safe to run more than once: missing resources are skipped.
set -uo pipefail
STATE_FILE="$(cd "$(dirname "$0")" && pwd)/.lab27.env"
[[ -f "$STATE_FILE" ]] || { echo "No $STATE_FILE: nothing to clean up."; exit 0; }
# shellcheck source=/dev/null
source "$STATE_FILE"
export AWS_REGION="${AWS_REGION:-ap-south-1}"
try() { "$@" >/dev/null 2>&1 && echo "  ✔ $*" || echo "  – skipped: $*"; }

echo "Lab 3: flow logs, alarm, log group, role"
[[ -n "${FLOW_LOG_ID:-}" ]] && try aws ec2 delete-flow-logs --flow-log-ids "$FLOW_LOG_ID"
try aws cloudwatch delete-alarms --alarm-names shopfast-lab27-db-port-rejects
try aws logs delete-metric-filter --log-group-name /shopfast/lab27/vpc-flow --filter-name db-port-rejects
try aws logs delete-log-group --log-group-name /shopfast/lab27/vpc-flow
try aws iam delete-role-policy --role-name shopfast-lab27-flowlogs-role --policy-name write-to-log-group
try aws iam delete-role --role-name shopfast-lab27-flowlogs-role

echo "Lab 2: custom NACL"
if [[ -n "${NACL_ID:-}" ]]; then
  ASSOC=$(aws ec2 describe-network-acls --network-acl-ids "$NACL_ID" \
    --query "NetworkAcls[0].Associations[?SubnetId=='${SUBNET_PUBLIC}'].NetworkAclAssociationId" --output text 2>/dev/null)
  DEFAULT_NACL=$(aws ec2 describe-network-acls --filters Name=vpc-id,Values="$VPC" Name=default,Values=true \
    --query 'NetworkAcls[0].NetworkAclId' --output text 2>/dev/null)
  [[ -n "$ASSOC" && "$ASSOC" != "None" ]] && try aws ec2 replace-network-acl-association --association-id "$ASSOC" --network-acl-id "$DEFAULT_NACL"
  try aws ec2 delete-network-acl --network-acl-id "$NACL_ID"
fi

echo "Lab 1: instances, security groups, network, IAM"
IDS="${INST_WEB:-} ${INST_DB:-}"
if [[ -n "${IDS// /}" ]]; then
  # shellcheck disable=SC2086
  try aws ec2 terminate-instances --instance-ids $IDS
  echo "  waiting for instances to terminate (1-2 minutes)..."
  # shellcheck disable=SC2086
  aws ec2 wait instance-terminated --instance-ids $IDS 2>/dev/null
fi
# sg-db references sg-web, so delete sg-db first.
[[ -n "${SG_DB:-}" ]] && try aws ec2 delete-security-group --group-id "$SG_DB"
[[ -n "${SG_WEB:-}" ]] && try aws ec2 delete-security-group --group-id "$SG_WEB"
[[ -n "${SUBNET_PUBLIC:-}" ]] && try aws ec2 delete-subnet --subnet-id "$SUBNET_PUBLIC"
[[ -n "${SUBNET_DATA:-}" ]] && try aws ec2 delete-subnet --subnet-id "$SUBNET_DATA"
[[ -n "${RT_PUBLIC:-}" ]] && try aws ec2 delete-route-table --route-table-id "$RT_PUBLIC"
if [[ -n "${IGW:-}" ]]; then
  try aws ec2 detach-internet-gateway --internet-gateway-id "$IGW" --vpc-id "$VPC"
  try aws ec2 delete-internet-gateway --internet-gateway-id "$IGW"
fi
[[ -n "${VPC:-}" ]] && try aws ec2 delete-vpc --vpc-id "$VPC"
if [[ -n "${ROLE:-}" ]]; then
  try aws iam remove-role-from-instance-profile --instance-profile-name "$ROLE" --role-name "$ROLE"
  try aws iam delete-instance-profile --instance-profile-name "$ROLE"
  try aws iam detach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
  try aws iam delete-role --role-name "$ROLE"
fi

echo
echo "Left-over check (should print nothing):"
aws ec2 describe-vpcs --filters Name=tag:Project,Values=shopfast-lab27 --query 'Vpcs[].VpcId' --output text
aws ec2 describe-instances --filters Name=tag:Project,Values=shopfast-lab27 \
  Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].InstanceId' --output text
if [[ -n "${VPC:-}" ]] && aws ec2 describe-vpcs --vpc-ids "$VPC" >/dev/null 2>&1; then
  echo "VPC $VPC still exists (instances still terminating?). Run ./cleanup.sh again in a minute."
else
  rm -f "$STATE_FILE"
  echo "✅ All 2.7 lab resources deleted."
fi
