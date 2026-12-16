#!/usr/bin/env bash
# Day 4 - Tell the garage how to park your cars: Huddle, Scatter, Rows.
#   city-pg-cluster   = Huddle  (cluster: one AZ, same rack area, lowest latency)
#   city-pg-spread    = Scatter (spread: every car on different hardware, max 7 per AZ)
#   city-pg-partition = Rows    (partition: up to 7 rows per AZ, each row its own racks)
# Usage: bash placement-groups.sh          # create (if missing) and show all three
#        bash placement-groups.sh where    # which group / partition each Day 4 car is in
# Cost: placement groups are free. You only pay for instances you launch into them.
set -euo pipefail
R=${AWS_REGION:-$(aws configure get region || true)}; R=${R:-us-east-1}

if [[ "${1:-}" == "where" ]]; then
  aws ec2 describe-instances --region "$R" --filters Name=tag:Project,Values=day04-city \
    Name=instance-state-name,Values=running,stopped --output table \
    --query "Reservations[].Instances[].{Name:Tags[?Key=='Name']|[0].Value,AZ:Placement.AvailabilityZone,Group:Placement.GroupName,Partition:Placement.PartitionNumber,HostId:Placement.HostId}"
  exit 0
fi

make() {  # name strategy [extra args]
  if aws ec2 describe-placement-groups --region "$R" --group-names "$1" >/dev/null 2>&1; then
    echo "exists : $1"
  else
    aws ec2 create-placement-group --region "$R" --group-name "$1" --strategy "$2" "${@:3}" \
      --tag-specifications "ResourceType=placement-group,Tags=[{Key=Project,Value=day04-city}]" >/dev/null
    echo "created: $1 ($2)"
  fi
}
make city-pg-cluster cluster
make city-pg-spread spread
make city-pg-partition partition --partition-count 3

aws ec2 describe-placement-groups --region "$R" --filters Name=tag:Project,Values=day04-city --output table \
  --query "PlacementGroups[].{Name:GroupName,Strategy:Strategy,Partitions:PartitionCount,SpreadLevel:SpreadLevel,State:State}"
cat <<'TXT'

Try it:
  NAME=city-spread-1 PLACEMENT_GROUP=city-pg-spread bash launch-lab-cars.sh
  NAME=city-spread-2 PLACEMENT_GROUP=city-pg-spread bash launch-lab-cars.sh
  bash placement-groups.sh where
Cluster groups want bigger, network-heavy types (c7i, c7gn...). t3.micro may be refused or pointless there.
TXT
