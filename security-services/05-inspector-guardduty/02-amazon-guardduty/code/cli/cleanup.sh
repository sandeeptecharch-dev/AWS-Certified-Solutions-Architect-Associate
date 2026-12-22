#!/usr/bin/env bash
# 🧹 Labs 2 and 3 cleanup: instance, snapshots, VPC, alert rule, topic, and the detector
# (only if this lab created it: deleting a detector deletes all its findings).
set -euo pipefail
CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab115.env"
[ -f "$STATE_FILE" ] || { echo "No state file, nothing to clean."; exit 0; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION

if [ -n "${INSTANCE:-}" ]; then
  echo "Terminating $INSTANCE"
  aws ec2 terminate-instances --instance-ids "$INSTANCE" >/dev/null || true
  aws ec2 wait instance-terminated --instance-ids "$INSTANCE" || true
fi
for SNAP in ${SNAPSHOTS:-}; do
  echo "Deleting snapshot $SNAP"
  aws ec2 delete-snapshot --snapshot-id "$SNAP" || true
done
for SG in ${APP_SG:-} ${QUARANTINE_SG:-}; do
  aws ec2 delete-security-group --group-id "$SG" >/dev/null || true
done
[ -z "${SUBNET:-}" ] || aws ec2 delete-subnet --subnet-id "$SUBNET" || true
[ -z "${VPC:-}" ] || aws ec2 delete-vpc --vpc-id "$VPC" || true

if [ -n "${RULE:-}" ]; then
  echo "Deleting rule $RULE"
  aws events remove-targets --rule "$RULE" --ids sns >/dev/null || true
  aws events delete-rule --name "$RULE" || true
fi
[ -z "${TOPIC_ARN:-}" ] || aws sns delete-topic --topic-arn "$TOPIC_ARN" || true

if [ "${DETECTOR_CREATED:-no}" = "yes" ]; then
  echo "Deleting detector $DETECTOR (this lab created it)"
  aws guardduty delete-detector --detector-id "$DETECTOR" || true
else
  echo "Leaving detector ${DETECTOR:-} on: it was here before the lab. Archive the [SAMPLE] findings in the console."
fi

rm -f "$STATE_FILE" "$CLI_DIR/.findings.json"
echo "Done. Leftovers? aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=shopfast-lab115"
