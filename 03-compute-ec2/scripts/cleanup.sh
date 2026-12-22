#!/usr/bin/env bash
# Day 3 - Return every rental car and shred the blueprints.
# Deletes, in the current Region (or REGION=xx-xxxx-x), everything tagged Project=day03-city:
#   instances -> AMIs (deregister) -> their snapshots -> security groups.
# Usage: bash cleanup.sh            or   REGION=eu-west-1 bash cleanup.sh
set -euo pipefail
R=${REGION:-${AWS_REGION:-$(aws configure get region)}}
F="Name=tag:Project,Values=day03-city"
echo "Cleaning Day 3 resources in $R"

IDS=$(aws ec2 describe-instances --region "$R" --filters "$F" \
  Name=instance-state-name,Values=pending,running,stopping,stopped \
  --query "Reservations[].Instances[].InstanceId" --output text)
if [[ -n "$IDS" ]]; then
  echo "Terminating: $IDS"
  aws ec2 terminate-instances --region "$R" --instance-ids $IDS >/dev/null
  aws ec2 wait instance-terminated --region "$R" --instance-ids $IDS
fi

for AMI in $(aws ec2 describe-images --region "$R" --owners self --filters "$F" \
               --query "Images[].ImageId" --output text); do
  SNAPS=$(aws ec2 describe-images --region "$R" --image-ids "$AMI" \
    --query "Images[0].BlockDeviceMappings[].Ebs.SnapshotId" --output text)
  echo "Deregistering $AMI"
  aws ec2 deregister-image --region "$R" --image-id "$AMI"
  for S in $SNAPS; do
    echo "Deleting snapshot $S"
    aws ec2 delete-snapshot --region "$R" --snapshot-id "$S"
  done
done

for SG in $(aws ec2 describe-security-groups --region "$R" --filters "$F" \
              --query "SecurityGroups[].GroupId" --output text); do
  # Remove rules that reference other SGs first, so groups can be deleted in any order.
  aws ec2 describe-security-groups --region "$R" --group-ids "$SG" \
    --query "SecurityGroups[0].IpPermissions" --output json > /tmp/perm-$SG.json
  [[ "$(cat /tmp/perm-$SG.json)" != "[]" ]] && aws ec2 revoke-security-group-ingress \
    --region "$R" --group-id "$SG" --ip-permissions "file:///tmp/perm-$SG.json" >/dev/null || true
done
for SG in $(aws ec2 describe-security-groups --region "$R" --filters "$F" \
              --query "SecurityGroups[].GroupId" --output text); do
  echo "Deleting security group $SG"
  aws ec2 delete-security-group --region "$R" --group-id "$SG"
done
echo "Done. Check the EC2 console: Instances, AMIs, Snapshots, Security Groups."
