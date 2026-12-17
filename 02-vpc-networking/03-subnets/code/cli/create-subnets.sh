#!/usr/bin/env bash
# Build a 2-AZ, 3-tier subnet layout for ShopFast with the AWS CLI:
#   VPC 10.0.0.0/16
#   public 10.0.0.0/24 + 10.0.1.0/24 | app 10.0.16.0/20 + 10.0.32.0/20 | data 10.0.64.0/24 + 10.0.65.0/24
# FREE: creates only a VPC and subnets (no gateways, no servers).
# Prereqs: AWS CLI v2, signed in (aws configure sso). Everything is tagged Project=shopfast-lab23.
set -euo pipefail

export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab23"

tags() { # tags <resource-type> <name>
  echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$TAG_PROJECT},{Key=Environment,Value=dev},{Key=Owner,Value=platform-team}]"
}

AZ_A=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)
AZ_B=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[1].ZoneName' --output text)
echo "Region $AWS_REGION, AZs $AZ_A $AZ_B"

VPC_ID=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 \
  --tag-specifications "$(tags vpc ${TAG_PROJECT}-vpc)" --query 'Vpc.VpcId' --output text)
aws ec2 wait vpc-available --vpc-ids "$VPC_ID"
echo "VPC $VPC_ID"

mk_subnet() { # mk_subnet <cidr> <az> <name> <tier>
  aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block "$1" --availability-zone "$2" \
    --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$3},{Key=Tier,Value=$4},{Key=Project,Value=$TAG_PROJECT}]" \
    --query 'Subnet.SubnetId' --output text
}

for spec in \
  "10.0.0.0/24  $AZ_A public-a public" "10.0.1.0/24  $AZ_B public-b public" \
  "10.0.16.0/20 $AZ_A app-a    app"    "10.0.32.0/20 $AZ_B app-b    app" \
  "10.0.64.0/24 $AZ_A data-a   data"   "10.0.65.0/24 $AZ_B data-b   data"; do
  read -r cidr az name tier <<<"$spec"
  id=$(mk_subnet "$cidr" "$az" "${TAG_PROJECT}-${name}" "$tier")
  printf '%-10s %-14s %-12s %s\n' "$name" "$cidr" "$az" "$id"
done

echo
echo "Done. VPC_ID=$VPC_ID"
echo "Try the overlap test:  aws ec2 create-subnet --vpc-id $VPC_ID --cidr-block 10.0.20.0/24 --availability-zone $AZ_B"
echo "Clean up with:         ./cleanup.sh"
