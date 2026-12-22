#!/usr/bin/env bash
# 🧹 Cleanup for all 11.6 labs. Removes only what the lab scripts created (recorded in .lab116.env).
# Detective graph and Security Hub CSPM are turned off ONLY if the lab turned them on.
set -euo pipefail

CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab116.env"
PREFIX="shopfast-lab116"
[ -f "$STATE_FILE" ] || { echo "No state file, nothing to clean."; exit 0; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION="${LAB_REGION:-${AWS_REGION:-ap-south-1}}"
export AWS_DEFAULT_REGION="$AWS_REGION" # AWS CLI v1 only reads this one
ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
if [ -n "${LAB_ACCOUNT:-}" ] && [ "$LAB_ACCOUNT" != "$ACCOUNT_ID" ]; then
  echo "The lab ran in account $LAB_ACCOUNT, but you are signed in to $ACCOUNT_ID. Stopping."; exit 1
fi

FAILED=0
try() { "$@" >/dev/null || { echo "  could not run: $*"; FAILED=1; }; }

if [ -n "${GRAPH_CREATED:-}" ]; then
  echo "Deleting the Detective graph (💰 this stops the per-GB billing)"
  try aws detective delete-graph --graph-arn "$GRAPH_CREATED"
fi

if [ -n "${TOPIC_ARN:-}" ]; then
  echo "Deleting the EventBridge rule and SNS topic"
  try aws events remove-targets --rule "$PREFIX-investigate" --ids sns
  try aws events delete-rule --name "$PREFIX-investigate"
  try aws sns delete-topic --topic-arn "$TOPIC_ARN"
fi
[ -z "${ACTION_ARN:-}" ] || try aws securityhub delete-action-target --action-target-arn "$ACTION_ARN"
for RULE in "${RULE_RAISE:-}" "${RULE_SUPPRESS:-}"; do
  [ -z "$RULE" ] || try aws securityhub batch-delete-automation-rules --automation-rules-arns "$RULE"
done
[ -z "${INSIGHT_ARN:-}" ] || try aws securityhub delete-insight --insight-arn "$INSIGHT_ARN"

if [ -n "${SAMPLES_IMPORTED:-}" ] && [ -f "$CLI_DIR/.findings.json" ]; then
  echo "Archiving the sample findings (Security Hub deletes archived findings after 30 days)"
  NOW="$(date -u +%Y-%m-%dT%H:%M:%S.000Z)"
  sed -e 's/"RecordState": "ACTIVE"/"RecordState": "ARCHIVED"/' \
      -e "s/\"UpdatedAt\": \"[^\"]*\"/\"UpdatedAt\": \"$NOW\"/" "$CLI_DIR/.findings.json" > "$CLI_DIR/.archive.json"
  try aws securityhub batch-import-findings --cli-input-json "file://$CLI_DIR/.archive.json"
fi

if [ "${HUB_CREATED:-}" = "yes" ]; then
  echo "Turning off Security Hub CSPM (this lab turned it on)"
  try aws securityhub disable-security-hub
fi

if [ "$FAILED" = "1" ]; then
  echo "Some steps failed (see above). The state file is kept so you can run this again."
  exit 1
fi
rm -f "$STATE_FILE" "$CLI_DIR/.findings.json" "$CLI_DIR/.archive.json"
echo "Done. Check that Detective is off: aws detective list-graphs --region $AWS_REGION"
