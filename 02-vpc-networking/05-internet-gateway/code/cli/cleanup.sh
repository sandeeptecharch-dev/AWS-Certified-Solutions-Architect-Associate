#!/usr/bin/env bash
# Delete everything created by create-igw.sh (tag Project=shopfast-lab25).
# Order: IGW (detach, delete) -> route tables -> subnets -> VPC.
set -euo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="${TAG_PROJECT:-shopfast-lab25}"

for VPC_ID in $(aws ec2 describe-vpcs --filters Name=tag:Project,Values="$TAG_PROJECT" --query 'Vpcs[].VpcId' --output text); do
  for IGW in $(aws ec2 describe-internet-gateways --filters Name=attachment.vpc-id,Values="$VPC_ID" \
      --query 'InternetGateways[].InternetGatewayId' --output text); do
    aws ec2 detach-internet-gateway --internet-gateway-id "$IGW" --vpc-id "$VPC_ID"
    aws ec2 delete-internet-gateway --internet-gateway-id "$IGW" && echo "deleted $IGW"
  done
  for RT in $(aws ec2 describe-route-tables --filters Name=vpc-id,Values="$VPC_ID" \
      --query 'RouteTables[?!(Associations[?Main==`true`])].RouteTableId' --output text); do
    for A in $(aws ec2 describe-route-tables --route-table-ids "$RT" \
        --query 'RouteTables[0].Associations[?SubnetId].RouteTableAssociationId' --output text); do
      aws ec2 disassociate-route-table --association-id "$A"
    done
    aws ec2 delete-route-table --route-table-id "$RT" && echo "deleted $RT"
  done
  for S in $(aws ec2 describe-subnets --filters Name=vpc-id,Values="$VPC_ID" --query 'Subnets[].SubnetId' --output text); do
    aws ec2 delete-subnet --subnet-id "$S" && echo "deleted $S"
  done
  aws ec2 delete-vpc --vpc-id "$VPC_ID" && echo "deleted $VPC_ID"
done
# Detached IGWs left over from an interrupted run
for IGW in $(aws ec2 describe-internet-gateways --filters Name=tag:Project,Values="$TAG_PROJECT" \
    --query 'InternetGateways[?length(Attachments)==`0`].InternetGatewayId' --output text); do
  aws ec2 delete-internet-gateway --internet-gateway-id "$IGW" && echo "deleted $IGW"
done
echo "Cleanup finished."
