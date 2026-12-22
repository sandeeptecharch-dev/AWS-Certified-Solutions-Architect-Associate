#!/usr/bin/env bash
# Day 3 - Share a golden AMI with another account, an OU or the whole organization (Lab 4).
# City analogy: lend your car blueprint to a partner garage. You stay the owner.
# If the blueprint is in a locked safe (encrypted), they also need the safe key (KMS).
#
# Usage:
#   bash share-ami.sh <ami-id> account <12-digit-account-id> [--with-snapshots]
#   bash share-ami.sh <ami-id> org     <organization-arn>
#   bash share-ami.sh <ami-id> ou      <ou-arn>
#   bash share-ami.sh <ami-id> show                               # who can launch it?
#   bash share-ami.sh <ami-id> unshare <12-digit-account-id>
#
# --with-snapshots also grants createVolumePermission on the AMI's snapshots,
# which the other account needs if it wants to COPY the AMI (launching does not need it).
# Sharing is per Region: copy the AMI first (copy-ami-region.sh) to share elsewhere.
# Free. Nothing is copied or moved.
set -euo pipefail

AMI=${1:?ami-id required}
MODE=${2:?mode required: account | org | ou | show | unshare}
TARGET=${3:-}

snapshots() {
  aws ec2 describe-images --image-ids "$AMI" \
    --query "Images[0].BlockDeviceMappings[].Ebs.SnapshotId" --output text
}

check_encryption() {
  for s in $(snapshots); do
    read -r enc key < <(aws ec2 describe-snapshots --snapshot-ids "$s" \
      --query "Snapshots[0].[Encrypted,KmsKeyId]" --output text)
    if [[ "$enc" == "True" ]]; then
      alias=$(aws kms list-aliases --key-id "$key" --query "Aliases[0].AliasName" --output text 2>/dev/null || echo "?")
      echo "⚠️  Snapshot $s is ENCRYPTED with $key ($alias)"
      if [[ "$alias" == "alias/aws/ebs" ]]; then
        echo "   AWS managed key: this AMI CANNOT be shared. Copy it with a customer managed key:"
        echo "   aws ec2 copy-image --source-image-id $AMI --source-region \$AWS_REGION --name ${AMI}-cmk --encrypted --kms-key-id <your-cmk-arn>"
        exit 1
      fi
      echo "   Also allow the other account to use this key: add it to the key policy"
      echo "   (kms:Decrypt, kms:DescribeKey, kms:CreateGrant, kms:ReEncrypt*, kms:GenerateDataKey*)."
    fi
  done
}

case "$MODE" in
  account)
    [[ "$TARGET" =~ ^[0-9]{12}$ ]] || { echo "Give a 12-digit account ID" >&2; exit 1; }
    check_encryption
    aws ec2 modify-image-attribute --image-id "$AMI" \
      --launch-permission "Add=[{UserId=$TARGET}]"
    echo "✅ $TARGET can now launch $AMI in this Region."
    if [[ "${4:-}" == "--with-snapshots" ]]; then
      for s in $(snapshots); do
        aws ec2 modify-snapshot-attribute --snapshot-id "$s" \
          --attribute createVolumePermission --operation-type add --user-ids "$TARGET"
        echo "✅ $TARGET can now copy snapshot $s"
      done
    fi ;;
  org)
    check_encryption
    aws ec2 modify-image-attribute --image-id "$AMI" \
      --launch-permission "Add=[{OrganizationArn=$TARGET}]"
    echo "✅ Every account in $TARGET can now launch $AMI." ;;
  ou)
    check_encryption
    aws ec2 modify-image-attribute --image-id "$AMI" \
      --launch-permission "Add=[{OrganizationalUnitArn=$TARGET}]"
    echo "✅ Every account in OU $TARGET can now launch $AMI." ;;
  unshare)
    aws ec2 modify-image-attribute --image-id "$AMI" \
      --launch-permission "Remove=[{UserId=$TARGET}]"
    for s in $(snapshots); do
      aws ec2 modify-snapshot-attribute --snapshot-id "$s" \
        --attribute createVolumePermission --operation-type remove --user-ids "$TARGET" || true
    done
    echo "Removed $TARGET from $AMI." ;;
  show) ;;
  *) echo "Unknown mode $MODE" >&2; exit 1 ;;
esac

echo
echo "Launch permissions on $AMI:"
aws ec2 describe-image-attribute --image-id "$AMI" --attribute launchPermission \
  --query "LaunchPermissions" --output table
