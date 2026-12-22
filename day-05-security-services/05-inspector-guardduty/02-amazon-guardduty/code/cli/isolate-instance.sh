#!/usr/bin/env bash
# Contain a hacked EC2 instance: tag → cut the network → snapshot the disks → stop.
# It does NOT terminate: the disk is evidence.
# 💰 COST: snapshots ~$0.05 per GB-month. A stopped instance still pays for its disk.
# Usage: ./isolate-instance.sh i-0123456789abcdef0
set -euo pipefail

CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab115.env"
[ -f "$STATE_FILE" ] || { echo "Run ./real-finding-lab.sh first."; exit 1; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION
TARGET="${1:?Usage: ./isolate-instance.sh <instance-id>}"
[ "$TARGET" = "${INSTANCE:-}" ] || { echo "Safety: this lab script only isolates the lab instance (${INSTANCE:-none})."; exit 1; }

OLD_SGS=$(aws ec2 describe-instances --instance-ids "$TARGET" \
  --query 'Reservations[0].Instances[0].SecurityGroups[].GroupId' --output text | tr '\t' ' ')

echo "1/4 Tag it, so everybody knows (old security groups: $OLD_SGS)"
aws ec2 create-tags --resources "$TARGET" \
  --tags Key=SecurityStatus,Value=quarantined "Key=OriginalSecurityGroups,Value=$OLD_SGS"

echo "2/4 Cut the network: only the empty quarantine group $QUARANTINE_SG"
aws ec2 modify-instance-attribute --instance-id "$TARGET" --groups "$QUARANTINE_SG"

echo "3/4 Snapshot every disk (evidence)"
SNAPSHOTS=$(aws ec2 create-snapshots --instance-specification "InstanceId=$TARGET" \
  --description "Evidence $TARGET" \
  --tag-specifications "ResourceType=snapshot,Tags=[{Key=Project,Value=shopfast-lab115},{Key=Evidence,Value=$TARGET}]" \
  --query 'Snapshots[].SnapshotId' --output text | tr '\t' ' ')
echo "SNAPSHOTS=\"$SNAPSHOTS\"" >> "$STATE_FILE"
echo "    $SNAPSHOTS"

echo "4/4 Stop it. Security groups do not filter the VPC DNS resolver, so DNS lookups would go on."
echo "    (In a real case, capture the memory BEFORE this step: stopping erases it.)"
aws ec2 stop-instances --instance-ids "$TARGET" --query 'StoppingInstances[0].CurrentState.Name' --output text

echo "Contained. Next in a real incident: revoke the instance role's sessions (see 02 notes.md, section 6b)."
