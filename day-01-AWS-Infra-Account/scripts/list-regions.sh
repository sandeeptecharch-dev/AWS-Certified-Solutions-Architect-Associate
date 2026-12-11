#!/usr/bin/env bash
# Day 1 - List every AWS Region with its friendly name and opt-in status.
# City analogy: print the list of every city where AWS has built a campus.
# Usage: bash list-regions.sh
# Needs: AWS CLI v2 with credentials (AWS CloudShell works out of the box)
set -euo pipefail

printf "%-18s %-38s %s\n" "REGION" "NAME" "STATUS"
printf "%-18s %-38s %s\n" "------" "----" "------"

aws ec2 describe-regions --all-regions \
  --query "sort_by(Regions,&RegionName)[].[RegionName,OptInStatus]" \
  --output text |
while read -r region status; do
  name=$(aws ssm get-parameter \
    --name "/aws/service/global-infrastructure/regions/${region}/longName" \
    --query "Parameter.Value" --output text 2>/dev/null || echo "?")
  case "$status" in
    opt-in-not-required) label="on by default" ;;
    opted-in)            label="enabled (opt-in)" ;;
    not-opted-in)        label="needs opt-in" ;;
    *)                   label="$status" ;;
  esac
  printf "%-18s %-38s %s\n" "$region" "$name" "$label"
done

total=$(aws ec2 describe-regions --all-regions --query "length(Regions)" --output text)
echo
echo "Total Regions visible to this account: $total"
