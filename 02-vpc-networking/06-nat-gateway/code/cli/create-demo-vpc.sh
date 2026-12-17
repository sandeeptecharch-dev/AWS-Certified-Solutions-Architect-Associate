#!/usr/bin/env bash
# Lab 2, step 1: build the Demo VPC from earlier lessons, WITHOUT a NAT gateway.
#   demo-public  10.0.0.0/24  (route 0.0.0.0/0 -> IGW)   EC2 instance A (public IP)
#   demo-private 10.0.16.0/20 (local route only)         EC2 instance B (private IP only)
# 💰 COSTS MONEY: two t3.micro (~$0.0112/hour each, may be free tier) + A's public IPv4 ($0.005/hour).
# No SSH keys: both instances get an SSM role so you can run commands with Session Manager / Run Command.
# Everything is tagged Project=shopfast-lab26 so cleanup.sh can find it. IDs are saved to .lab26.env.
# Prereqs: AWS CLI v2, signed in (aws configure sso), permission to create IAM roles.
set -euo pipefail

export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab26"
STATE_FILE="$(dirname "$0")/.lab26.env"
ROLE="${TAG_PROJECT}-ssm-role"
tags() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$TAG_PROJECT},{Key=Environment,Value=dev}]"; }

AZ_A=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)

# --- Network -------------------------------------------------------------------------------
VPC_ID=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 --tag-specifications "$(tags vpc demo-vpc)" \
  --query 'Vpc.VpcId' --output text)
aws ec2 wait vpc-available --vpc-ids "$VPC_ID"
aws ec2 modify-vpc-attribute --vpc-id "$VPC_ID" --enable-dns-hostnames   # SSM needs DNS names

IGW_ID=$(aws ec2 create-internet-gateway --tag-specifications "$(tags internet-gateway demo-igw)" \
  --query 'InternetGateway.InternetGatewayId' --output text)
aws ec2 attach-internet-gateway --internet-gateway-id "$IGW_ID" --vpc-id "$VPC_ID"

PUB=$(aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block 10.0.0.0/24 --availability-zone "$AZ_A" \
  --tag-specifications "$(tags subnet demo-public)" --query 'Subnet.SubnetId' --output text)
PRIV=$(aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block 10.0.16.0/20 --availability-zone "$AZ_A" \
  --tag-specifications "$(tags subnet demo-private)" --query 'Subnet.SubnetId' --output text)

RT_PUB=$(aws ec2 create-route-table --vpc-id "$VPC_ID" --tag-specifications "$(tags route-table demo-public)" \
  --query 'RouteTable.RouteTableId' --output text)
aws ec2 create-route --route-table-id "$RT_PUB" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW_ID" >/dev/null
aws ec2 associate-route-table --route-table-id "$RT_PUB" --subnet-id "$PUB" >/dev/null

RT_PRIV=$(aws ec2 create-route-table --vpc-id "$VPC_ID" --tag-specifications "$(tags route-table demo-private)" \
  --query 'RouteTable.RouteTableId' --output text)
aws ec2 associate-route-table --route-table-id "$RT_PRIV" --subnet-id "$PRIV" >/dev/null   # local route only

# Security group: NO inbound rules (nobody can connect in). Default egress = all outbound.
SG_ID=$(aws ec2 create-security-group --vpc-id "$VPC_ID" --group-name "${TAG_PROJECT}-instances" \
  --description "Lab 2.6 instances: no inbound, all outbound" \
  --tag-specifications "$(tags security-group ${TAG_PROJECT}-instances)" --query GroupId --output text)

# --- IAM role for SSM (least privilege: AWS managed AmazonSSMManagedInstanceCore only) ----
aws iam create-role --role-name "$ROLE" \
  --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}' \
  --tags Key=Project,Value=$TAG_PROJECT >/dev/null
aws iam attach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
aws iam create-instance-profile --instance-profile-name "$ROLE" >/dev/null
aws iam add-role-to-instance-profile --instance-profile-name "$ROLE" --role-name "$ROLE"
echo "Waiting 15s for the IAM instance profile to propagate..."
sleep 15

# --- Two instances (Amazon Linux 2023, IMDSv2 only, encrypted root volume) -----------------
AMI=$(aws ssm get-parameter --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value --output text)
launch() {  # $1 = subnet, $2 = name, $3 = true/false public IP
  aws ec2 run-instances --image-id "$AMI" --instance-type t3.micro \
    --network-interfaces "DeviceIndex=0,SubnetId=$1,Groups=$SG_ID,AssociatePublicIpAddress=$3" \
    --iam-instance-profile Name="$ROLE" \
    --metadata-options HttpTokens=required \
    --block-device-mappings 'DeviceName=/dev/xvda,Ebs={Encrypted=true,VolumeType=gp3}' \
    --tag-specifications "$(tags instance "$2")" "$(tags volume "$2")" \
    --query 'Instances[0].InstanceId' --output text
}
INST_A=$(launch "$PUB" demo-ec2-a true)
INST_B=$(launch "$PRIV" demo-ec2-b false)
aws ec2 wait instance-running --instance-ids "$INST_A" "$INST_B"

cat > "$STATE_FILE" <<STATE
export AWS_REGION=$AWS_REGION
VPC_ID=$VPC_ID
IGW_ID=$IGW_ID
PUB_SUBNET=$PUB
PRIV_SUBNET=$PRIV
RT_PUBLIC=$RT_PUB
RT_PRIVATE=$RT_PRIV
SG_ID=$SG_ID
INST_A=$INST_A
INST_B=$INST_B
ROLE=$ROLE
STATE

echo "VPC $VPC_ID | demo-public $PUB | demo-private $PRIV"
echo "Instance A (public) $INST_A | Instance B (private) $INST_B"
echo "Route table demo-private ($RT_PRIV) has only the local route, so B has NO internet yet."
echo "Next: ./test-from-b.sh   (expected: B never shows up in SSM, because it can't call out)"
echo "Then: ./add-nat.sh"
# Expected output (IDs differ):
#   VPC vpc-0a1b... | demo-public subnet-0aa... | demo-private subnet-0bb...
#   Instance A (public) i-0aa... | Instance B (private) i-0bb...
