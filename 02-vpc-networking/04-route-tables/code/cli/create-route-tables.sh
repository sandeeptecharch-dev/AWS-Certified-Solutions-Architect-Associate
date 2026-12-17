#!/usr/bin/env bash
# Build ShopFast's three kinds of route table in one AZ with the AWS CLI:
#   rt-public : local + 0.0.0.0/0 -> IGW   -> public-a 10.0.0.0/24
#   rt-app-a  : local (+ NAT in prod)      -> app-a    10.0.16.0/20
#   rt-data   : local only                 -> data-a   10.0.64.0/24
# FREE: no NAT gateway, no servers. Tagged Project=shopfast-lab24 for cleanup.sh.
# Prereqs: AWS CLI v2, signed in (aws configure sso).
set -euo pipefail

export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab24"
tags() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$TAG_PROJECT},{Key=Environment,Value=dev}]"; }

AZ_A=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)

# 1. VPC + IGW
VPC_ID=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 --tag-specifications "$(tags vpc ${TAG_PROJECT}-vpc)" \
  --query 'Vpc.VpcId' --output text)
aws ec2 wait vpc-available --vpc-ids "$VPC_ID"
IGW_ID=$(aws ec2 create-internet-gateway --tag-specifications "$(tags internet-gateway ${TAG_PROJECT}-igw)" \
  --query 'InternetGateway.InternetGatewayId' --output text)
aws ec2 attach-internet-gateway --internet-gateway-id "$IGW_ID" --vpc-id "$VPC_ID"
echo "VPC $VPC_ID   IGW $IGW_ID"

# 2. Three subnets in AZ-a
mk_subnet() { aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block "$1" --availability-zone "$AZ_A" \
  --tag-specifications "$(tags subnet "$2")" --query 'Subnet.SubnetId' --output text; }
PUB_A=$(mk_subnet 10.0.0.0/24  ${TAG_PROJECT}-public-a)
APP_A=$(mk_subnet 10.0.16.0/20 ${TAG_PROJECT}-app-a)
DATA_A=$(mk_subnet 10.0.64.0/24 ${TAG_PROJECT}-data-a)

# 3. Route tables + routes + EXPLICIT associations
mk_rt() { aws ec2 create-route-table --vpc-id "$VPC_ID" --tag-specifications "$(tags route-table "$1")" \
  --query 'RouteTable.RouteTableId' --output text; }
RT_PUB=$(mk_rt ${TAG_PROJECT}-rt-public)
RT_APP=$(mk_rt ${TAG_PROJECT}-rt-app-a)
RT_DATA=$(mk_rt ${TAG_PROJECT}-rt-data)

aws ec2 create-route --route-table-id "$RT_PUB" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW_ID" >/dev/null
# In production rt-app-a would also get:
#   aws ec2 create-route --route-table-id $RT_APP --destination-cidr-block 0.0.0.0/0 --nat-gateway-id <NAT_ID>   # COSTS MONEY

aws ec2 associate-route-table --route-table-id "$RT_PUB"  --subnet-id "$PUB_A"  >/dev/null
aws ec2 associate-route-table --route-table-id "$RT_APP"  --subnet-id "$APP_A"  >/dev/null
aws ec2 associate-route-table --route-table-id "$RT_DATA" --subnet-id "$DATA_A" >/dev/null

echo "rt-public $RT_PUB -> $PUB_A"
echo "rt-app-a  $RT_APP -> $APP_A"
echo "rt-data   $RT_DATA -> $DATA_A"
echo
echo "Audit it:     python3 route_audit.py --vpc-id $VPC_ID"
echo "Clean up:     ./cleanup.sh"
