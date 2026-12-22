#!/usr/bin/env bash
# 🧹 Delete everything the three labs made (ALB, web ACL, logs, VPC). Safe to run again if a step fails.
set -euo pipefail
CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab113.env"
[ -f "$STATE_FILE" ] || { echo "No state file, nothing to clean."; exit 0; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION
FAILED=0
# retry COMMAND...: some deletes must wait until AWS has released a dependency
retry() {
  for _ in $(seq 1 18); do
    if "$@" >/dev/null 2>"$CLI_DIR/.last-error"; then return 0; fi
    grep -qiE 'NotFound|does not exist|NonexistentItem' "$CLI_DIR/.last-error" && return 0
    sleep 10
  done
  echo "  FAILED: $*"; cat "$CLI_DIR/.last-error"; FAILED=1
}

echo "1/4 Load balancer (stops the biggest cost)"
if [ -n "${ALB_ARN:-}" ]; then
  aws wafv2 disassociate-web-acl --resource-arn "$ALB_ARN" 2>/dev/null || true
  retry aws elbv2 delete-load-balancer --load-balancer-arn "$ALB_ARN"
  aws elbv2 wait load-balancers-deleted --load-balancer-arns "$ALB_ARN" || true
fi

echo "2/4 Web ACL"
if [ -n "${ACL_ID:-}" ]; then
  # shellcheck disable=SC2329  # called through retry
  delete_acl() {
    local lock
    lock=$(aws wafv2 get-web-acl --name shopfast-lab113 --scope REGIONAL --id "$ACL_ID" --query LockToken --output text) || return 1
    aws wafv2 delete-web-acl --name shopfast-lab113 --scope REGIONAL --id "$ACL_ID" --lock-token "$lock"
  }
  retry delete_acl
fi

echo "3/4 Log group"
[ -n "${LOG_GROUP:-}" ] && retry aws logs delete-log-group --log-group-name "$LOG_GROUP"

echo "4/4 Network"
[ -n "${SG:-}" ] && retry aws ec2 delete-security-group --group-id "$SG"
[ -n "${SUBNET_A:-}" ] && retry aws ec2 delete-subnet --subnet-id "$SUBNET_A"
[ -n "${SUBNET_B:-}" ] && retry aws ec2 delete-subnet --subnet-id "$SUBNET_B"
if [ -n "${IGW:-}" ]; then
  aws ec2 detach-internet-gateway --internet-gateway-id "$IGW" --vpc-id "$VPC" 2>/dev/null || true
  retry aws ec2 delete-internet-gateway --internet-gateway-id "$IGW"
fi
[ -n "${VPC:-}" ] && retry aws ec2 delete-vpc --vpc-id "$VPC"

rm -f "$CLI_DIR/.rules.json" "$CLI_DIR/.last-error" "$CLI_DIR/waf-logs.json"
if [ "$FAILED" = 0 ]; then
  rm -f "$STATE_FILE"
  echo "Done. Check that nothing is left (expected: no lines):"
else
  echo "Some deletes failed. The state file is kept: fix the error above and run cleanup.sh again."
fi
aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=shopfast-lab113 \
  --query 'ResourceTagMappingList[].ResourceARN' --output text
exit "$FAILED"
