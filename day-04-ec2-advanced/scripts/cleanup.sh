#!/usr/bin/env bash
# Day 4 - Return every car, unhitch and scrap the trailers, shred the photocopies,
# empty the warehouse, hand back the number plate and the SIM card.
# Deletes, in the current Region (or REGION=xx-xxxx-x), everything tagged Project=day04-city:
#   EIPs -> extra ENIs -> instances -> volumes -> snapshots -> EFS (mount targets, file system)
#   -> placement groups -> security groups.
# Usage: bash cleanup.sh       or   REGION=eu-west-1 bash cleanup.sh   (for a copied snapshot)
set -euo pipefail
R=${REGION:-${AWS_REGION:-$(aws configure get region)}}
F="Name=tag:Project,Values=day04-city"
q() { aws "$@" --region "$R" --output text; }
echo "Cleaning Day 4 resources in $R"

for A in $(q ec2 describe-addresses --filters "$F" --query "Addresses[].AllocationId"); do
  ASSOC=$(q ec2 describe-addresses --allocation-ids "$A" --query "Addresses[0].AssociationId")
  [[ "$ASSOC" != "None" ]] && aws ec2 disassociate-address --region "$R" --association-id "$ASSOC"
  echo "Releasing Elastic IP $A"; aws ec2 release-address --region "$R" --allocation-id "$A"
done

for E in $(q ec2 describe-network-interfaces --filters "$F" --query "NetworkInterfaces[].NetworkInterfaceId"); do
  ATT=$(q ec2 describe-network-interfaces --network-interface-ids "$E" --query "NetworkInterfaces[0].Attachment.AttachmentId")
  if [[ "$ATT" != "None" ]]; then
    aws ec2 detach-network-interface --region "$R" --attachment-id "$ATT" --force
    aws ec2 wait network-interface-available --region "$R" --network-interface-ids "$E"
  fi
  echo "Deleting ENI $E"; aws ec2 delete-network-interface --region "$R" --network-interface-id "$E"
done

IDS=$(q ec2 describe-instances --filters "$F" Name=instance-state-name,Values=pending,running,stopping,stopped \
  --query "Reservations[].Instances[].InstanceId")
if [[ -n "$IDS" ]]; then
  echo "Terminating: $IDS"
  aws ec2 terminate-instances --region "$R" --instance-ids $IDS >/dev/null
  aws ec2 wait instance-terminated --region "$R" --instance-ids $IDS
fi

for V in $(q ec2 describe-volumes --filters "$F" --query "Volumes[].VolumeId"); do
  if [[ "$(q ec2 describe-volumes --volume-ids "$V" --query 'Volumes[0].State')" == "in-use" ]]; then
    aws ec2 detach-volume --region "$R" --volume-id "$V" --force >/dev/null
    aws ec2 wait volume-available --region "$R" --volume-ids "$V"
  fi
  echo "Deleting volume $V"; aws ec2 delete-volume --region "$R" --volume-id "$V"
done

for S in $(q ec2 describe-snapshots --owner-ids self --filters "$F" --query "Snapshots[].SnapshotId"); do
  echo "Deleting snapshot $S"; aws ec2 delete-snapshot --region "$R" --snapshot-id "$S"
done

for FS in $(q efs describe-file-systems --query "FileSystems[?Tags[?Key=='Project' && Value=='day04-city']].FileSystemId"); do
  for MT in $(q efs describe-mount-targets --file-system-id "$FS" --query "MountTargets[].MountTargetId"); do
    echo "Deleting mount target $MT"; aws efs delete-mount-target --region "$R" --mount-target-id "$MT"
  done
  until [[ "$(q efs describe-mount-targets --file-system-id "$FS" --query 'length(MountTargets)')" == "0" ]]; do sleep 5; done
  echo "Deleting file system $FS"; aws efs delete-file-system --region "$R" --file-system-id "$FS"
done

for PG in $(q ec2 describe-placement-groups --filters "$F" --query "PlacementGroups[].GroupName"); do
  echo "Deleting placement group $PG"; aws ec2 delete-placement-group --region "$R" --group-name "$PG"
done

# Security groups: remove cross-references first, then delete. Mount target ENIs can take
# a minute to disappear, so retry a few times.
for SG in $(q ec2 describe-security-groups --filters "$F" --query "SecurityGroups[].GroupId"); do
  aws ec2 describe-security-groups --region "$R" --group-ids "$SG" \
    --query "SecurityGroups[0].IpPermissions" --output json > "/tmp/perm-$SG.json"
  [[ "$(cat /tmp/perm-$SG.json)" != "[]" ]] && aws ec2 revoke-security-group-ingress --region "$R" \
    --group-id "$SG" --ip-permissions "file:///tmp/perm-$SG.json" >/dev/null || true
done
for SG in $(q ec2 describe-security-groups --filters "$F" --query "SecurityGroups[].GroupId"); do
  for i in 1 2 3 4 5 6; do
    aws ec2 delete-security-group --region "$R" --group-id "$SG" 2>/dev/null && { echo "Deleted security group $SG"; break; }
    sleep 10
  done
done
echo "Done. Check: Instances, Volumes, Snapshots, Elastic IPs, Network Interfaces, EFS, Placement Groups."
echo "Copied a snapshot to another Region? Run: REGION=<that-region> bash cleanup.sh"
