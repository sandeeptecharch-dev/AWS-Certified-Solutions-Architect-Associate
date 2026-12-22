#!/usr/bin/env bash
# 🧹 Lab 3 cleanup: remediation, rules, remediation role; then (only if this lab created them)
# stop + delete the recorder and delivery channel and delete the Config bucket.
set -euo pipefail
CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/../../../01-systems-manager/code/cli/.lab112.env"
[ -f "$STATE_FILE" ] || { echo "No state file, nothing to clean."; exit 0; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION

echo "Deleting remediation configuration and rules"
aws configservice delete-remediation-configuration --config-rule-name shopfast-lab112-restricted-ssh 2>/dev/null || true
for RULE in ${CONFIG_RULES//,/ }; do
  aws configservice delete-config-rule --config-rule-name "$RULE" 2>/dev/null || true
done

if [ -n "${CONFIG_REM_ROLE:-}" ]; then
  aws iam delete-role-policy --role-name "$CONFIG_REM_ROLE" --policy-name revoke-open-ssh 2>/dev/null || true
  aws iam delete-role --role-name "$CONFIG_REM_ROLE" 2>/dev/null || true
fi

if [ -n "${CONFIG_RECORDER:-}" ] && [ "${CONFIG_REUSED:-no}" != "yes" ]; then
  echo "Stopping and deleting the recorder and delivery channel (this lab created them)"
  aws configservice stop-configuration-recorder --configuration-recorder-name "$CONFIG_RECORDER" || true
  aws configservice delete-delivery-channel --delivery-channel-name default || true
  aws configservice delete-configuration-recorder --configuration-recorder-name "$CONFIG_RECORDER" || true
fi

if [ -n "${CONFIG_BUCKET:-}" ]; then
  echo "Emptying and deleting $CONFIG_BUCKET"
  aws s3 rm "s3://$CONFIG_BUCKET" --recursive --only-show-errors || true
  aws s3api delete-bucket --bucket "$CONFIG_BUCKET" || true
fi

sed -i.bak '/^CONFIG_/d' "$STATE_FILE" && rm -f "$STATE_FILE.bak"
rm -f "$CLI_DIR/.config-bucket-policy.json"
echo "Done. (AWSServiceRoleForConfig is left in place: it is free and other tools use it.)"
