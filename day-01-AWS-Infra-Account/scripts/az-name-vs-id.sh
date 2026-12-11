#!/usr/bin/env bash
# Day 1 - Show how AZ Names map to AZ IDs in YOUR account.
# City analogy: the AZ Name is the "Hall 1" printed on your cinema ticket;
# the AZ ID is the real hall number. Compare your output with a friend's.
# Usage: bash az-name-vs-id.sh [region]      e.g. bash az-name-vs-id.sh ap-south-1
set -euo pipefail

region="${1:-${AWS_REGION:-${AWS_DEFAULT_REGION:-us-east-1}}}"
account=$(aws sts get-caller-identity --query Account --output text)

echo "Account: $account   Region: $region"
echo
printf "%-16s -> %-12s %s\n" "AZ NAME" "AZ ID" "STATE"
printf "%-16s    %-12s %s\n" "-------" "-----" "-----"

aws ec2 describe-availability-zones --region "$region" \
  --filters Name=zone-type,Values=availability-zone \
  --query "sort_by(AvailabilityZones,&ZoneName)[].[ZoneName,ZoneId,State]" \
  --output text |
while read -r name id state; do
  printf "%-16s -> %-12s %s\n" "$name" "$id" "$state"
done

echo
echo "Tip: share the AZ ID (not the name) when two accounts must use the same physical AZ."
