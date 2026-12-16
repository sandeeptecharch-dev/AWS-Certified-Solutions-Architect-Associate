#!/usr/bin/env bash
# Delete everything tagged Project=shopfast-lab21 in the right order:
# NAT -> Elastic IP -> subnets -> route tables -> IGW -> VPC.
# Usage: ./cleanup.sh            (prompts before deleting)
set -euo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG="Name=tag:Project,Values=shopfast-lab21"

VPCS=$(aws ec2 describe-vpcs --filters "$TAG" --query 'Vpcs[].VpcId' --output text)
[[ -z "$VPCS" ]] && { echo "Nothing tagged shopfast-lab21 in $AWS_REGION."; exit 0; }
echo "Will delete VPC(s) $VPCS and everything in them (Region $AWS_REGION)."
read -r -p "Type 'yes' to continue: " OK; [[ "$OK" == "yes" ]] || exit 1

for VPC in $VPCS; do
  # 1. NAT gateways (stop billing first)
  NATS=$(aws ec2 describe-nat-gateways --filter Name=vpc-id,Values="$VPC" Name=state,Values=available,pending \
         --query 'NatGateways[].NatGatewayId' --output text)
  for N in $NATS; do aws ec2 delete-nat-gateway --nat-gateway-id "$N" >/dev/null; echo "deleting $N"; done
  [[ -n "$NATS" ]] && aws ec2 wait nat-gateway-deleted --nat-gateway-ids $NATS

  # 2. Subnets
  for S in $(aws ec2 describe-subnets --filters Name=vpc-id,Values="$VPC" --query 'Subnets[].SubnetId' --output text); do
    aws ec2 delete-subnet --subnet-id "$S"; echo "deleted $S"
  done

  # 3. Non-main route tables
  for RT in $(aws ec2 describe-route-tables --filters Name=vpc-id,Values="$VPC" \
      --query 'RouteTables[?!(Associations[?Main])].RouteTableId' --output text); do
    aws ec2 delete-route-table --route-table-id "$RT"; echo "deleted $RT"
  done

  # 4. Internet Gateway
  for IGW in $(aws ec2 describe-internet-gateways --filters Name=attachment.vpc-id,Values="$VPC" \
      --query 'InternetGateways[].InternetGatewayId' --output text); do
    aws ec2 detach-internet-gateway --internet-gateway-id "$IGW" --vpc-id "$VPC"
    aws ec2 delete-internet-gateway --internet-gateway-id "$IGW"; echo "deleted $IGW"
  done

  # 5. VPC
  aws ec2 delete-vpc --vpc-id "$VPC"; echo "deleted $VPC"
done

# 6. Elastic IPs (released after NAT is gone; idle EIPs cost $0.005/hour)
for A in $(aws ec2 describe-addresses --filters "$TAG" --query 'Addresses[].AllocationId' --output text); do
  aws ec2 release-address --allocation-id "$A"; echo "released $A"
done

echo "Cleanup complete. Verify: aws ec2 describe-vpcs --filters $TAG"
