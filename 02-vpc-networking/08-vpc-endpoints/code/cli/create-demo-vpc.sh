#!/usr/bin/env bash
# Lab 2, step 1: build a PRIVATE-ONLY Demo VPC (no Internet Gateway, no NAT) + instance B + a lab bucket.
#   Demo VPC 10.0.0.0/16 (DNS support + DNS hostnames ON: interface endpoints' private DNS needs both)
#   demo-private 10.0.16.0/20, route table demo-private = local route only
#   demo-ec2-b   t3.micro, private IP only, SSM role, NO inbound rules
#   S3 bucket    shopfast-lab28-<account>-<random> with one test object (hello.txt)
# 💰 COSTS MONEY: one t3.micro (~$0.0112/hour, may be free tier) + a few KB in S3 (fractions of a cent).
# NO endpoints yet. add-ssm-endpoints.sh and add-s3-gateway-endpoint.sh add them.
# Everything is tagged Project=shopfast-lab28 so cleanup.sh can find it. IDs are saved to .lab28.env.
# Prereqs: AWS CLI v2, signed in (aws configure sso), permission to create IAM roles, VPCs and buckets.
set -euo pipefail

export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab28"
STATE_FILE="$(dirname "$0")/.lab28.env"
ROLE="${TAG_PROJECT}-ssm-role"
tags() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$TAG_PROJECT},{Key=Environment,Value=dev}]"; }

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
AZ_A=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)

# --- Network: VPC + one private subnet + its own route table. NO IGW, NO NAT. -----------------
VPC_ID=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 --tag-specifications "$(tags vpc demo-vpc)" \
  --query 'Vpc.VpcId' --output text)
aws ec2 wait vpc-available --vpc-ids "$VPC_ID"
aws ec2 modify-vpc-attribute --vpc-id "$VPC_ID" --enable-dns-support '{"Value":true}'
aws ec2 modify-vpc-attribute --vpc-id "$VPC_ID" --enable-dns-hostnames '{"Value":true}'

PRIV=$(aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block 10.0.16.0/20 --availability-zone "$AZ_A" \
  --tag-specifications "$(tags subnet demo-private)" --query 'Subnet.SubnetId' --output text)
RT_PRIV=$(aws ec2 create-route-table --vpc-id "$VPC_ID" --tag-specifications "$(tags route-table demo-private)" \
  --query 'RouteTable.RouteTableId' --output text)
aws ec2 associate-route-table --route-table-id "$RT_PRIV" --subnet-id "$PRIV" >/dev/null

# Instance SG: no inbound at all. Default egress (all) stays, but there is no path out anyway.
SG_INST=$(aws ec2 create-security-group --vpc-id "$VPC_ID" --group-name "${TAG_PROJECT}-instance" \
  --description "Lab 2.8 instance B: no inbound" \
  --tag-specifications "$(tags security-group ${TAG_PROJECT}-instance)" --query GroupId --output text)

# Endpoint SG: interface endpoints accept HTTPS (443) from inside the VPC only.
SG_VPCE=$(aws ec2 create-security-group --vpc-id "$VPC_ID" --group-name "${TAG_PROJECT}-vpce" \
  --description "Lab 2.8 interface endpoints: 443 from the VPC" \
  --tag-specifications "$(tags security-group ${TAG_PROJECT}-vpce)" --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id "$SG_VPCE" \
  --ip-permissions 'IpProtocol=tcp,FromPort=443,ToPort=443,IpRanges=[{CidrIp=10.0.0.0/16,Description="HTTPS from Demo VPC"}]' >/dev/null

# --- Lab bucket with one object (private, encrypted by default) -----------------------------
BUCKET="${TAG_PROJECT}-${ACCOUNT_ID}-$RANDOM"
aws s3api create-bucket --bucket "$BUCKET" --create-bucket-configuration LocationConstraint="$AWS_REGION" >/dev/null
aws s3api put-bucket-tagging --bucket "$BUCKET" --tagging "TagSet=[{Key=Project,Value=$TAG_PROJECT}]"
echo "Hello from ShopFast lesson 2.8 - you reached S3 privately!" | aws s3 cp - "s3://$BUCKET/hello.txt" >/dev/null

# --- IAM role: SSM core (AWS managed) + read ONE bucket only (least privilege) --------------
aws iam create-role --role-name "$ROLE" \
  --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}' \
  --tags Key=Project,Value=$TAG_PROJECT >/dev/null
aws iam attach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
aws iam put-role-policy --role-name "$ROLE" --policy-name read-lab-bucket --policy-document "{
  \"Version\":\"2012-10-17\",
  \"Statement\":[
    {\"Effect\":\"Allow\",\"Action\":\"s3:ListBucket\",\"Resource\":\"arn:aws:s3:::$BUCKET\"},
    {\"Effect\":\"Allow\",\"Action\":\"s3:GetObject\",\"Resource\":\"arn:aws:s3:::$BUCKET/*\"}]}"
aws iam create-instance-profile --instance-profile-name "$ROLE" >/dev/null
aws iam add-role-to-instance-profile --instance-profile-name "$ROLE" --role-name "$ROLE"
echo "Waiting 15s for the IAM instance profile to propagate..."
sleep 15

# --- Instance B (Amazon Linux 2023 has the SSM agent and AWS CLI preinstalled) ------------
AMI=$(aws ssm get-parameter --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value --output text)
INST_B=$(aws ec2 run-instances --image-id "$AMI" --instance-type t3.micro \
  --network-interfaces "DeviceIndex=0,SubnetId=$PRIV,Groups=$SG_INST,AssociatePublicIpAddress=false" \
  --iam-instance-profile Name="$ROLE" \
  --metadata-options HttpTokens=required \
  --block-device-mappings 'DeviceName=/dev/xvda,Ebs={Encrypted=true,VolumeType=gp3}' \
  --tag-specifications "$(tags instance demo-ec2-b)" "$(tags volume demo-ec2-b)" \
  --query 'Instances[0].InstanceId' --output text)
aws ec2 wait instance-running --instance-ids "$INST_B"

cat > "$STATE_FILE" <<STATE
export AWS_REGION=$AWS_REGION
VPC_ID=$VPC_ID
PRIV_SUBNET=$PRIV
RT_PRIVATE=$RT_PRIV
SG_INST=$SG_INST
VPCE_SG=$SG_VPCE
INST_B=$INST_B
BUCKET=$BUCKET
ROLE=$ROLE
STATE

echo "VPC $VPC_ID (no IGW, no NAT) | demo-private $PRIV | route table $RT_PRIV (local only)"
echo "Instance B $INST_B | Bucket s3://$BUCKET/hello.txt"
echo "Next: ./test-from-b.sh   (expected: B never shows up in SSM: it has no path to the SSM service)"
# Expected output (IDs differ):
#   VPC vpc-0a1b... (no IGW, no NAT) | demo-private subnet-0bb... | route table rtb-0cc... (local only)
#   Instance B i-0bb... | Bucket s3://shopfast-lab28-111122223333-12345/hello.txt
