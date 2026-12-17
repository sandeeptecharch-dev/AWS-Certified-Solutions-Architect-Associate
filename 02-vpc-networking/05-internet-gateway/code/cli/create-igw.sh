#!/usr/bin/env bash
# Watch a subnet turn public: build VPC + subnet + route table first, then (after you press Enter)
# create the Internet Gateway, attach it and add 0.0.0.0/0 -> IGW.
# FREE: no servers, no public IPs. Tagged Project=shopfast-lab25 for cleanup.sh.
# Prereqs: AWS CLI v2, signed in (aws configure sso).
set -euo pipefail

export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab25"
tags() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$TAG_PROJECT},{Key=Environment,Value=dev}]"; }

AZ_A=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)

VPC_ID=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 --tag-specifications "$(tags vpc ${TAG_PROJECT}-vpc)" \
  --query 'Vpc.VpcId' --output text)
aws ec2 wait vpc-available --vpc-ids "$VPC_ID"
PUB_A=$(aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block 10.0.0.0/24 --availability-zone "$AZ_A" \
  --tag-specifications "$(tags subnet ${TAG_PROJECT}-public-a)" --query 'Subnet.SubnetId' --output text)
RT_PUB=$(aws ec2 create-route-table --vpc-id "$VPC_ID" --tag-specifications "$(tags route-table ${TAG_PROJECT}-rt-public)" \
  --query 'RouteTable.RouteTableId' --output text)
aws ec2 associate-route-table --route-table-id "$RT_PUB" --subnet-id "$PUB_A" >/dev/null
echo "VPC $VPC_ID  subnet $PUB_A  route table $RT_PUB"
echo
echo "The subnet has NO Internet Gateway yet, so it is isolated. Check it now:"
echo "  python3 ../../../04-route-tables/code/cli/route_audit.py --tag-project $TAG_PROJECT"
read -r -p "Press Enter to add the Internet Gateway... "

# Key 1: create + attach
IGW_ID=$(aws ec2 create-internet-gateway --tag-specifications "$(tags internet-gateway ${TAG_PROJECT}-igw)" \
  --query 'InternetGateway.InternetGatewayId' --output text)
aws ec2 attach-internet-gateway --internet-gateway-id "$IGW_ID" --vpc-id "$VPC_ID"
echo "IGW $IGW_ID attached: $(aws ec2 describe-internet-gateways --internet-gateway-ids "$IGW_ID" \
  --query 'InternetGateways[0].Attachments[0].State' --output text)"

# Key 2: default route
aws ec2 create-route --route-table-id "$RT_PUB" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW_ID" >/dev/null
echo "Route 0.0.0.0/0 -> $IGW_ID added to $RT_PUB. Run the audit again: the subnet is now public."
echo "Try deleting the attached IGW (it will fail):  aws ec2 delete-internet-gateway --internet-gateway-id $IGW_ID"
echo "Clean up with: ./cleanup.sh"
