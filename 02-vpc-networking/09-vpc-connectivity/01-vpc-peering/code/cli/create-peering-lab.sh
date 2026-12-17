#!/usr/bin/env bash
# Lab 1: three VPCs peered as a CHAIN: prod (10.0.0.0/16) <-> shared (10.100.0.0/16) <-> payments (10.3.0.0/16)
# There is deliberately NO prod <-> payments peering, to prove that peering is not transitive.
# Each VPC gets: one app subnet (x.x.16.0/20), its own route table, a test SG and one unattached ENI.
# ✅ FREE: VPCs, subnets, route tables, peerings and unattached ENIs cost nothing.
# Everything is tagged Project=shopfast-lab291. IDs are saved to .lab291.env for the other scripts.
# Prereqs: AWS CLI v2, signed in (aws configure sso), permission to create VPC resources.
set -euo pipefail

export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab291"
STATE_FILE="$(dirname "$0")/.lab291.env"
tags() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$TAG_PROJECT},{Key=Environment,Value=dev}]"; }

AZ_A=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)
: > "$STATE_FILE"

# make_vpc <name> <cidr> <app-subnet-cidr>  -> writes VPC_<name>, RT_<name>, ENI_<name> to the state file
make_vpc() {
  local name=$1 cidr=$2 subnet_cidr=$3 vpc subnet rt sg eni
  vpc=$(aws ec2 create-vpc --cidr-block "$cidr" --tag-specifications "$(tags vpc ${TAG_PROJECT}-$name)" \
    --query 'Vpc.VpcId' --output text)
  aws ec2 wait vpc-available --vpc-ids "$vpc"
  subnet=$(aws ec2 create-subnet --vpc-id "$vpc" --cidr-block "$subnet_cidr" --availability-zone "$AZ_A" \
    --tag-specifications "$(tags subnet ${TAG_PROJECT}-$name-app-a)" --query 'Subnet.SubnetId' --output text)
  rt=$(aws ec2 create-route-table --vpc-id "$vpc" --tag-specifications "$(tags route-table ${TAG_PROJECT}-$name-app)" \
    --query 'RouteTable.RouteTableId' --output text)
  aws ec2 associate-route-table --route-table-id "$rt" --subnet-id "$subnet" >/dev/null
  sg=$(aws ec2 create-security-group --vpc-id "$vpc" --group-name "${TAG_PROJECT}-$name-test" \
    --description "Lab 2.9.1 test ENI: HTTPS and ping from 10.0.0.0/8" \
    --tag-specifications "$(tags security-group ${TAG_PROJECT}-$name-test)" --query GroupId --output text)
  aws ec2 authorize-security-group-ingress --group-id "$sg" --ip-permissions \
    'IpProtocol=tcp,FromPort=443,ToPort=443,IpRanges=[{CidrIp=10.0.0.0/8,Description="HTTPS from ShopFast VPCs"}]' \
    'IpProtocol=icmp,FromPort=-1,ToPort=-1,IpRanges=[{CidrIp=10.0.0.0/8,Description="Ping from ShopFast VPCs"}]' >/dev/null
  eni=$(aws ec2 create-network-interface --subnet-id "$subnet" --groups "$sg" \
    --description "Reachability Analyzer test target ($name)" \
    --tag-specifications "$(tags network-interface ${TAG_PROJECT}-$name-test-eni)" \
    --query 'NetworkInterface.NetworkInterfaceId' --output text)
  printf 'VPC_%s=%s\nRT_%s=%s\nENI_%s=%s\n' "$name" "$vpc" "$name" "$rt" "$name" "$eni" >> "$STATE_FILE"
  echo "  $name: $vpc ($cidr), route table $rt, test ENI $eni"
}

echo "Creating VPCs in $AWS_REGION ($AZ_A)..."
make_vpc prod     10.0.0.0/16   10.0.16.0/20
make_vpc shared   10.100.0.0/16 10.100.16.0/20
make_vpc payments 10.3.0.0/16   10.3.16.0/20
# shellcheck disable=SC1090
source "$STATE_FILE"

# peer <name> <requester-vpc> <accepter-vpc> <rt-a> <cidr-a> <rt-b> <cidr-b>
peer() {
  local name=$1 a=$2 b=$3 rta=$4 cidra=$5 rtb=$6 cidrb=$7 pcx
  pcx=$(aws ec2 create-vpc-peering-connection --vpc-id "$a" --peer-vpc-id "$b" \
    --tag-specifications "$(tags vpc-peering-connection pcx-$name)" \
    --query 'VpcPeeringConnection.VpcPeeringConnectionId' --output text)
  aws ec2 wait vpc-peering-connection-exists --vpc-peering-connection-ids "$pcx"
  aws ec2 accept-vpc-peering-connection --vpc-peering-connection-id "$pcx" >/dev/null
  # Routes on BOTH sides
  aws ec2 create-route --route-table-id "$rta" --destination-cidr-block "$cidrb" --vpc-peering-connection-id "$pcx" >/dev/null
  aws ec2 create-route --route-table-id "$rtb" --destination-cidr-block "$cidra" --vpc-peering-connection-id "$pcx" >/dev/null
  echo "PCX_${name//-/_}=$pcx" >> "$STATE_FILE"
  echo "  pcx-$name: $pcx (routes added on both sides)"
}

echo "Peering as a chain..."
peer prod-shared     "$VPC_prod"   "$VPC_shared"   "$RT_prod"   10.0.0.0/16   "$RT_shared"   10.100.0.0/16
peer shared-payments "$VPC_shared" "$VPC_payments" "$RT_shared" 10.100.0.0/16 "$RT_payments" 10.3.0.0/16

echo
echo "Done. State saved in $STATE_FILE"
echo "Next: ./reachability-test.sh   (💰 \$0.10 per analysis, 2 analyses)"
