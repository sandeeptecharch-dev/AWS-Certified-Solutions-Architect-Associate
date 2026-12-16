#!/usr/bin/env bash
# Print every subnet in a VPC and whether it is PUBLIC (route to igw-),
# PRIVATE-NAT (route to nat-) or ISOLATED (local only), by reading route tables.
# Usage: ./show-subnet-types.sh <vpc-id>          Read-only, free.
set -euo pipefail
VPC_ID="${1:?usage: $0 <vpc-id>}"
export AWS_REGION="${AWS_REGION:-ap-south-1}"

MAIN_RT=$(aws ec2 describe-route-tables --filters Name=vpc-id,Values="$VPC_ID" Name=association.main,Values=true \
  --query 'RouteTables[0].RouteTableId' --output text)

printf "%-26s %-18s %-14s %-24s %s\n" SUBNET CIDR AZ ROUTE-TABLE TYPE
aws ec2 describe-subnets --filters Name=vpc-id,Values="$VPC_ID" \
  --query 'Subnets[].[SubnetId,CidrBlock,AvailabilityZone]' --output text |
while read -r SUBNET CIDR AZ; do
  RT=$(aws ec2 describe-route-tables --filters Name=association.subnet-id,Values="$SUBNET" \
        --query 'RouteTables[0].RouteTableId' --output text)
  [[ "$RT" == "None" ]] && RT="$MAIN_RT (main!)"
  TARGET=$(aws ec2 describe-route-tables --route-table-ids "${RT%% *}" \
        --query "RouteTables[0].Routes[?DestinationCidrBlock=='0.0.0.0/0'] | [0].[GatewayId,NatGatewayId]" --output text)
  case "$TARGET" in
    *igw-*) TYPE="PUBLIC" ;;
    *nat-*) TYPE="PRIVATE-NAT" ;;
    *)      TYPE="ISOLATED" ;;
  esac
  printf "%-26s %-18s %-14s %-24s %s\n" "$SUBNET" "$CIDR" "$AZ" "$RT" "$TYPE"
done
# Expected (lab without NAT):
# subnet-0aaa...  10.0.0.0/24   ap-south-1a  rtb-0pub...  PUBLIC
# subnet-0ccc...  10.0.16.0/20  ap-south-1a  rtb-0appa... ISOLATED
