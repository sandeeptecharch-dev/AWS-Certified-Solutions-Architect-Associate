#!/usr/bin/env bash
# Create the ShopFast DEV VPC CIDR layout (no gateways, so it is FREE):
#   VPC 10.2.0.0/16, 2 AZs x 3 tiers:
#   public 10.2.0.0/24, 10.2.1.0/24 | app 10.2.16.0/20, 10.2.32.0/20 | data 10.2.64.0/24, 10.2.65.0/24
# Usage: ./create-cidr-lab-vpc.sh            create
#        ./create-cidr-lab-vpc.sh --cleanup  delete everything tagged Project=shopfast-lab-cidr
set -euo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG=shopfast-lab-cidr

if [[ "${1:-}" == "--cleanup" ]]; then
  for VPC in $(aws ec2 describe-vpcs --filters Name=tag:Project,Values=$TAG --query 'Vpcs[].VpcId' --output text); do
    for S in $(aws ec2 describe-subnets --filters Name=vpc-id,Values="$VPC" --query 'Subnets[].SubnetId' --output text); do
      aws ec2 delete-subnet --subnet-id "$S"; echo "deleted $S"
    done
    for A in $(aws ec2 describe-vpcs --vpc-ids "$VPC" --query 'Vpcs[0].CidrBlockAssociationSet[1:].AssociationId' --output text); do
      aws ec2 disassociate-vpc-cidr-block --association-id "$A" >/dev/null; echo "removed secondary CIDR $A"
    done
    aws ec2 delete-vpc --vpc-id "$VPC"; echo "deleted $VPC"
  done
  exit 0
fi

tags() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$TAG},{Key=Environment,Value=dev}]"; }

AZ_A=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)
AZ_B=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[1].ZoneName' --output text)

VPC_ID=$(aws ec2 create-vpc --cidr-block 10.2.0.0/16 --tag-specifications "$(tags vpc shopfast-dev-cidr-lab)" \
  --query Vpc.VpcId --output text)
aws ec2 wait vpc-available --vpc-ids "$VPC_ID"
echo "VPC $VPC_ID 10.2.0.0/16"

while read -r CIDR AZ NAME; do
  aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block "$CIDR" --availability-zone "$AZ" \
    --tag-specifications "$(tags subnet "$NAME")" \
    --query 'Subnet.[CidrBlock,AvailabilityZone,AvailableIpAddressCount]' --output text
done <<LIST
10.2.0.0/24  $AZ_A shopfast-dev-public-a
10.2.1.0/24  $AZ_B shopfast-dev-public-b
10.2.16.0/20 $AZ_A shopfast-dev-app-a
10.2.32.0/20 $AZ_B shopfast-dev-app-b
10.2.64.0/24 $AZ_A shopfast-dev-data-a
10.2.65.0/24 $AZ_B shopfast-dev-data-b
LIST
# Expected:
# 10.2.0.0/24   ap-south-1a  251
# 10.2.16.0/20  ap-south-1a  4091
# ...
echo "Next: ./add-secondary-cidr.sh $VPC_ID 100.64.0.0/16   |   Cleanup: $0 --cleanup"
