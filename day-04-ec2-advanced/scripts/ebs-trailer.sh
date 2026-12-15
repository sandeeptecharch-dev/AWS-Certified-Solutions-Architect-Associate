#!/usr/bin/env bash
# Day 4 - The luggage trailer: create a gp3 volume next to a car, attach it,
# photocopy it (snapshot) and rebuild the copy in ANOTHER district (AZ).
#
# Usage:
#   bash ebs-trailer.sh create   [car-name]   # 1 GiB gp3 in the car's AZ, attach as /dev/sdf
#   bash ebs-trailer.sh snapshot              # snapshot city-trailer-1, wait until complete
#   bash ebs-trailer.sh restore  [az-index]   # new encrypted volume from the snapshot in another AZ
#   bash ebs-trailer.sh copy     <region>     # copy the snapshot to another Region (encrypted)
#   bash ebs-trailer.sh show                  # list Day 4 volumes and snapshots
# Default car: city-car-a. Default restore AZ index: 1 (the second AZ).
# Cost: gp3 about 0.08 USD per GiB-month, snapshots about 0.05 USD per GiB-month.
#       1 GiB for an hour is a fraction of a cent. Run cleanup.sh at the end.
set -euo pipefail
R=${AWS_REGION:-$(aws configure get region || true)}; R=${R:-us-east-1}
TAGS="{Key=Project,Value=day04-city}"
find_one() { aws ec2 "$@" --region "$R" --output text; }

case "${1:-show}" in
create)
  CAR=${2:-city-car-a}
  read -r IID AZ < <(find_one describe-instances --filters Name=tag:Name,Values="$CAR" \
    Name=instance-state-name,Values=running \
    --query "Reservations[0].Instances[0].[InstanceId,Placement.AvailabilityZone]")
  [[ "$IID" == "None" ]] && { echo "No running $CAR. Run launch-lab-cars.sh first." >&2; exit 1; }
  VOL=$(find_one create-volume --availability-zone "$AZ" --size 1 --volume-type gp3 \
    --tag-specifications "ResourceType=volume,Tags=[{Key=Name,Value=city-trailer-1},$TAGS]" \
    --query VolumeId)
  echo "Trailer $VOL created in $AZ (same district as $CAR)"
  aws ec2 wait volume-available --region "$R" --volume-ids "$VOL"
  find_one attach-volume --volume-id "$VOL" --instance-id "$IID" --device /dev/sdf --query State
  echo "Hitched to $CAR ($IID). Inside the car it shows up as /dev/nvme1n1 (Nitro) or /dev/xvdf." ;;
snapshot)
  VOL=$(find_one describe-volumes --filters Name=tag:Name,Values=city-trailer-1 --query "Volumes[0].VolumeId")
  SNAP=$(find_one create-snapshot --volume-id "$VOL" --description "Day 4 trailer photocopy" \
    --tag-specifications "ResourceType=snapshot,Tags=[{Key=Name,Value=city-trailer-snap},$TAGS]" \
    --query SnapshotId)
  echo "Snapshot $SNAP of $VOL started. Waiting..."
  aws ec2 wait snapshot-completed --region "$R" --snapshot-ids "$SNAP"
  echo "Snapshot complete." ;;
restore)
  IDX=${2:-1}
  SNAP=$(find_one describe-snapshots --owner-ids self --filters Name=tag:Name,Values=city-trailer-snap \
    --query "Snapshots[0].SnapshotId")
  AZ=$(find_one describe-availability-zones --filters Name=zone-type,Values=availability-zone \
    --query "sort_by(AvailabilityZones,&ZoneName)[$IDX].ZoneName")
  VOL=$(find_one create-volume --availability-zone "$AZ" --snapshot-id "$SNAP" --volume-type gp3 \
    --encrypted \
    --tag-specifications "ResourceType=volume,Tags=[{Key=Name,Value=city-trailer-2},$TAGS]" \
    --query VolumeId)
  echo "Rebuilt trailer $VOL in $AZ from $SNAP, encrypted with the default aws/ebs key."
  echo "Same data, new district, and now with a lock on it." ;;
copy)
  DEST=${2:?give a destination Region, e.g. eu-west-1}
  SNAP=$(find_one describe-snapshots --owner-ids self --filters Name=tag:Name,Values=city-trailer-snap \
    --query "Snapshots[0].SnapshotId")
  NEW=$(aws ec2 copy-snapshot --region "$DEST" --source-region "$R" --source-snapshot-id "$SNAP" \
    --encrypted --description "Day 4 trailer copy from $R" \
    --tag-specifications "ResourceType=snapshot,Tags=[{Key=Name,Value=city-trailer-snap-copy},$TAGS]" \
    --query SnapshotId --output text)
  echo "Copying $SNAP ($R) -> $NEW ($DEST). Remember: REGION=$DEST bash cleanup.sh later." ;;
show)
  aws ec2 describe-volumes --region "$R" --filters Name=tag:Project,Values=day04-city --output table \
    --query "Volumes[].{Name:Tags[?Key=='Name']|[0].Value,Id:VolumeId,AZ:AvailabilityZone,Type:VolumeType,GiB:Size,IOPS:Iops,Enc:Encrypted,State:State}"
  aws ec2 describe-snapshots --region "$R" --owner-ids self --filters Name=tag:Project,Values=day04-city --output table \
    --query "Snapshots[].{Name:Tags[?Key=='Name']|[0].Value,Id:SnapshotId,Vol:VolumeId,State:State,Enc:Encrypted,Tier:StorageTier}" ;;
*) echo "Unknown command $1" >&2; exit 1 ;;
esac
