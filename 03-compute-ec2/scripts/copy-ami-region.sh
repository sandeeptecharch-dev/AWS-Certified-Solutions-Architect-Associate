#!/usr/bin/env bash
# Day 3 - Copy an AMI to another Region (Lab 4, optional).
# City analogy: an AMI blueprint is kept at ONE city's factory. To build the same
# car in another city, send a copy of the blueprint there. The copy gets a new ID.
#
# Usage: bash copy-ami-region.sh <ami-id> <target-region> [kms-key-arn-in-target]
#   e.g. bash copy-ami-region.sh ami-0abc123 eu-west-1
# Cost: snapshot storage in the target Region + a small cross-Region data transfer.
set -euo pipefail

AMI=${1:?ami-id required}
DEST=${2:?target region required}
SRC=${AWS_REGION:-$(aws configure get region)}
NAME=$(aws ec2 describe-images --image-ids "$AMI" --query "Images[0].Name" --output text)

ARGS=(--region "$DEST" --source-region "$SRC" --source-image-id "$AMI" --name "$NAME-copy"
      --copy-image-tags --query ImageId --output text)
[[ -n "${3:-}" ]] && ARGS+=(--encrypted --kms-key-id "$3")

NEW=$(aws ec2 copy-image "${ARGS[@]}")
echo "Copying $AMI ($SRC) -> $NEW ($DEST). Waiting until available (can take 5-15 min)..."
aws ec2 wait image-available --region "$DEST" --image-ids "$NEW"
echo "✅ $NEW is available in $DEST. Note the NEW AMI ID: IDs are per Region."
echo "Cleanup later: REGION=$DEST bash cleanup.sh"
