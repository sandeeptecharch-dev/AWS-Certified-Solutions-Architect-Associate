#!/usr/bin/env bash
# 🧹 Lab 1 cleanup (run LAST, after 03-aws-config and 02-cloudtrail cleanups):
# terminates the instance, deletes the parameters, IAM role/profile and the lab VPC.
set -euo pipefail
STATE_FILE="$(cd "$(dirname "$0")" && pwd)/.lab112.env"
[ -f "$STATE_FILE" ] || { echo "No $STATE_FILE, nothing to clean."; exit 0; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION

if [ -n "${CT_TRAIL:-}" ] || [ -n "${CONFIG_BUCKET:-}" ]; then
  echo "Labs 2/3 are still recorded in $STATE_FILE. Run ../../../03-aws-config/code/cli/cleanup.sh and ../../../02-cloudtrail/code/cli/cleanup.sh first."
  exit 1
fi

if [ -n "${INSTANCE:-}" ]; then
  echo "Terminating $INSTANCE"
  aws ec2 terminate-instances --instance-ids "$INSTANCE" >/dev/null || true
  aws ec2 wait instance-terminated --instance-ids "$INSTANCE" || true
fi

if [ -n "${PARAM_PATH:-}" ]; then
  echo "Deleting parameters under $PARAM_PATH"
  aws ssm delete-parameters --names "$PARAM_PATH/LOG_LEVEL" "$PARAM_PATH/PAYMENT_API_KEY" \
    --query 'DeletedParameters' --output text || true
fi

if [ -n "${ROLE:-}" ]; then
  echo "Deleting IAM role and instance profile $ROLE"
  aws iam remove-role-from-instance-profile --instance-profile-name "$ROLE" --role-name "$ROLE" 2>/dev/null || true
  aws iam delete-instance-profile --instance-profile-name "$ROLE" 2>/dev/null || true
  aws iam detach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore 2>/dev/null || true
  aws iam delete-role --role-name "$ROLE" 2>/dev/null || true
fi

echo "Deleting network"
[ -n "${SG:-}" ] && { aws ec2 delete-security-group --group-id "$SG" || true; }
if [ -n "${RT:-}" ]; then
  for A in $(aws ec2 describe-route-tables --route-table-ids "$RT" \
      --query 'RouteTables[0].Associations[?!Main].RouteTableAssociationId' --output text 2>/dev/null); do
    aws ec2 disassociate-route-table --association-id "$A" || true
  done
  aws ec2 delete-route-table --route-table-id "$RT" || true
fi
[ -n "${SUBNET:-}" ] && { aws ec2 delete-subnet --subnet-id "$SUBNET" || true; }
if [ -n "${IGW:-}" ]; then
  aws ec2 detach-internet-gateway --internet-gateway-id "$IGW" --vpc-id "$VPC" || true
  aws ec2 delete-internet-gateway --internet-gateway-id "$IGW" || true
fi
[ -n "${VPC:-}" ] && { aws ec2 delete-vpc --vpc-id "$VPC" || true; }

rm -f "$STATE_FILE"
echo "Done. Check: aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=shopfast-lab112"
