#!/usr/bin/env bash
# Build a 2-AZ ShopFast lab VPC with the AWS CLI:
#   VPC 10.0.0.0/16, public 10.0.0.0/24 + 10.0.1.0/24, private app 10.0.16.0/20 + 10.0.32.0/20,
#   Internet Gateway, public route table, one private route table per AZ.
# Optional (COSTS MONEY): WITH_NAT=1 ./create-shopfast-vpc.sh  -> one NAT gateway in AZ-a.
#
# Prereqs: AWS CLI v2, signed in (aws configure sso / aws sso login). Free without NAT.
# All resources are tagged Project=shopfast-lab21 so cleanup.sh can find them.
set -euo pipefail

REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab21"
WITH_NAT="${WITH_NAT:-0}"
export AWS_REGION="$REGION"

tags() { # tags <resource-type> <name>
  echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$TAG_PROJECT},{Key=Environment,Value=dev},{Key=Owner,Value=platform-team}]"
}

AZ_A=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)
AZ_B=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[1].ZoneName' --output text)
echo "Region $REGION, AZs $AZ_A $AZ_B"

# 1. VPC + DNS hostnames
VPC_ID=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 \
  --tag-specifications "$(tags vpc shopfast-lab-vpc)" --query 'Vpc.VpcId' --output text)
aws ec2 wait vpc-available --vpc-ids "$VPC_ID"
aws ec2 modify-vpc-attribute --vpc-id "$VPC_ID" --enable-dns-hostnames '{"Value":true}'
echo "VPC        $VPC_ID"

# 2. Subnets (one per tier per AZ)
mk_subnet() { # mk_subnet <cidr> <az> <name>
  aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block "$1" --availability-zone "$2" \
    --tag-specifications "$(tags subnet "$3")" --query 'Subnet.SubnetId' --output text
}
PUB_A=$(mk_subnet 10.0.0.0/24  "$AZ_A" shopfast-lab-public-a)
PUB_B=$(mk_subnet 10.0.1.0/24  "$AZ_B" shopfast-lab-public-b)
APP_A=$(mk_subnet 10.0.16.0/20 "$AZ_A" shopfast-lab-app-a)
APP_B=$(mk_subnet 10.0.32.0/20 "$AZ_B" shopfast-lab-app-b)
echo "Subnets    public $PUB_A $PUB_B | app $APP_A $APP_B"

# 3. Internet Gateway
IGW_ID=$(aws ec2 create-internet-gateway --tag-specifications "$(tags internet-gateway shopfast-lab-igw)" \
  --query 'InternetGateway.InternetGatewayId' --output text)
aws ec2 attach-internet-gateway --internet-gateway-id "$IGW_ID" --vpc-id "$VPC_ID"
echo "IGW        $IGW_ID"

# 4. Public route table: 0.0.0.0/0 -> IGW
RT_PUB=$(aws ec2 create-route-table --vpc-id "$VPC_ID" \
  --tag-specifications "$(tags route-table shopfast-lab-rt-public)" --query 'RouteTable.RouteTableId' --output text)
aws ec2 create-route --route-table-id "$RT_PUB" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW_ID" >/dev/null
aws ec2 associate-route-table --route-table-id "$RT_PUB" --subnet-id "$PUB_A" >/dev/null
aws ec2 associate-route-table --route-table-id "$RT_PUB" --subnet-id "$PUB_B" >/dev/null

# 5. Private route tables, one per AZ (local route only for now)
RT_APP_A=$(aws ec2 create-route-table --vpc-id "$VPC_ID" \
  --tag-specifications "$(tags route-table shopfast-lab-rt-app-a)" --query 'RouteTable.RouteTableId' --output text)
RT_APP_B=$(aws ec2 create-route-table --vpc-id "$VPC_ID" \
  --tag-specifications "$(tags route-table shopfast-lab-rt-app-b)" --query 'RouteTable.RouteTableId' --output text)
aws ec2 associate-route-table --route-table-id "$RT_APP_A" --subnet-id "$APP_A" >/dev/null
aws ec2 associate-route-table --route-table-id "$RT_APP_B" --subnet-id "$APP_B" >/dev/null
echo "Routes     public $RT_PUB | app $RT_APP_A $RT_APP_B"

# 6. Optional NAT gateway (COSTS MONEY): single NAT in AZ-a, both app tables use it (dev pattern)
if [[ "$WITH_NAT" == "1" ]]; then
  echo "Creating NAT gateway (billing starts now: ~\$0.056/hour + data)..."
  EIP_ALLOC=$(aws ec2 allocate-address --domain vpc \
    --tag-specifications "$(tags elastic-ip shopfast-lab-nat-eip)" --query AllocationId --output text)
  NAT_ID=$(aws ec2 create-nat-gateway --subnet-id "$PUB_A" --allocation-id "$EIP_ALLOC" \
    --tag-specifications "$(tags natgateway shopfast-lab-nat-a)" --query 'NatGateway.NatGatewayId' --output text)
  aws ec2 wait nat-gateway-available --nat-gateway-ids "$NAT_ID"
  for RT in "$RT_APP_A" "$RT_APP_B"; do
    aws ec2 create-route --route-table-id "$RT" --destination-cidr-block 0.0.0.0/0 --nat-gateway-id "$NAT_ID" >/dev/null
  done
  echo "NAT        $NAT_ID"
fi

echo
echo "Done. Check with: ./show-subnet-types.sh $VPC_ID"
echo "Clean up with:   ./cleanup.sh"
