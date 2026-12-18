#!/usr/bin/env bash
# Lab 1 (2.7): a tiny ShopFast with two servers and a security group chain.
#   web  : public subnet 10.0.0.0/24, public IP, Python web server on port 80
#   db   : data subnet 10.0.64.0/24, NO public IP, NO internet route, fake "database" on port 5432
#   sg-web: 80 from YOUR IP only (no SSH: we use SSM Run Command)
#   sg-db : 5432 from sg-web only (SG referencing), and NO outbound rules
# 💰 COST: 2 x t3.micro (free tier eligible; else ~$0.0112/hour each in Mumbai) + 1 public IPv4 ($0.005/hour).
#    Everything else is free. Run ./cleanup.sh the same day.
# Everything is tagged Project=shopfast-lab27. IDs are saved to .lab27.env for the other 2.7 scripts.
# Prereqs: AWS CLI v2 signed in (aws configure sso), curl; permission for EC2, VPC, IAM (role + instance profile).
set -euo pipefail

export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab27"
STATE_FILE="$(cd "$(dirname "$0")" && pwd)/.lab27.env"
INSTANCE_TYPE="${INSTANCE_TYPE:-t3.micro}"
AMI="resolve:ssm:/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
tags() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$TAG_PROJECT},{Key=Environment,Value=dev}]"; }
save() { echo "$1=$2" >> "$STATE_FILE"; }

MY_IP="$(curl -s https://checkip.amazonaws.com | tr -d '[:space:]')"
AZ_A=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)
: > "$STATE_FILE"
save AWS_REGION "$AWS_REGION"; save MY_IP "$MY_IP"
echo "Region $AWS_REGION, AZ $AZ_A, your public IP $MY_IP"

# ---- Network: VPC, IGW, public subnet (route to IGW), data subnet (local only) ----------
VPC=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 --tag-specifications "$(tags vpc ${TAG_PROJECT}-vpc)" \
  --query Vpc.VpcId --output text)
aws ec2 wait vpc-available --vpc-ids "$VPC"
aws ec2 modify-vpc-attribute --vpc-id "$VPC" --enable-dns-hostnames
save VPC "$VPC"

IGW=$(aws ec2 create-internet-gateway --tag-specifications "$(tags internet-gateway ${TAG_PROJECT}-igw)" \
  --query InternetGateway.InternetGatewayId --output text)
aws ec2 attach-internet-gateway --internet-gateway-id "$IGW" --vpc-id "$VPC"
save IGW "$IGW"

PUB=$(aws ec2 create-subnet --vpc-id "$VPC" --cidr-block 10.0.0.0/24 --availability-zone "$AZ_A" \
  --tag-specifications "$(tags subnet ${TAG_PROJECT}-public-a)" --query Subnet.SubnetId --output text)
DATA=$(aws ec2 create-subnet --vpc-id "$VPC" --cidr-block 10.0.64.0/24 --availability-zone "$AZ_A" \
  --tag-specifications "$(tags subnet ${TAG_PROJECT}-data-a)" --query Subnet.SubnetId --output text)
save SUBNET_PUBLIC "$PUB"; save SUBNET_DATA "$DATA"

RT_PUB=$(aws ec2 create-route-table --vpc-id "$VPC" --tag-specifications "$(tags route-table ${TAG_PROJECT}-public)" \
  --query RouteTable.RouteTableId --output text)
aws ec2 create-route --route-table-id "$RT_PUB" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW" >/dev/null
aws ec2 associate-route-table --route-table-id "$RT_PUB" --subnet-id "$PUB" >/dev/null
save RT_PUBLIC "$RT_PUB"
# The data subnet stays on the main route table: local route only, no internet at all.

# ---- Security groups -------------------------------------------------------------------
SG_WEB=$(aws ec2 create-security-group --vpc-id "$VPC" --group-name "${TAG_PROJECT}-web-sg" \
  --description "Lab 2.7 web: HTTP from the student's IP only" \
  --tag-specifications "$(tags security-group ${TAG_PROJECT}-web-sg)" --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id "$SG_WEB" --ip-permissions \
  "IpProtocol=tcp,FromPort=80,ToPort=80,IpRanges=[{CidrIp=${MY_IP}/32,Description=\"HTTP from my laptop\"}]" >/dev/null

SG_DB=$(aws ec2 create-security-group --vpc-id "$VPC" --group-name "${TAG_PROJECT}-db-sg" \
  --description "Lab 2.7 db: 5432 from web SG only, no outbound" \
  --tag-specifications "$(tags security-group ${TAG_PROJECT}-db-sg)" --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id "$SG_DB" --ip-permissions \
  "IpProtocol=tcp,FromPort=5432,ToPort=5432,UserIdGroupPairs=[{GroupId=${SG_WEB},Description=\"web tier to db\"}]" >/dev/null
# Remove the default allow-all outbound rule: the DB only answers, it never starts connections.
aws ec2 revoke-security-group-egress --group-id "$SG_DB" \
  --ip-permissions 'IpProtocol=-1,IpRanges=[{CidrIp=0.0.0.0/0}]' >/dev/null
save SG_WEB "$SG_WEB"; save SG_DB "$SG_DB"

# ---- IAM role so SSM Run Command can reach the web server (no SSH, no port 22) ---------
ROLE="${TAG_PROJECT}-ssm-role"
aws iam create-role --role-name "$ROLE" --tags "Key=Project,Value=$TAG_PROJECT" \
  --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
aws iam attach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
aws iam create-instance-profile --instance-profile-name "$ROLE" >/dev/null
aws iam add-role-to-instance-profile --instance-profile-name "$ROLE" --role-name "$ROLE"
save ROLE "$ROLE"
echo "Waiting 15 s for the new instance profile to be usable..."; sleep 15

# ---- Instances --------------------------------------------------------------------------
WEB_UD='#!/bin/bash
mkdir -p /srv/web && echo "ShopFast web OK (lab 2.7)" > /srv/web/index.html
systemd-run --unit=shopfast-web python3 -m http.server 80 --directory /srv/web'
DB_UD='#!/bin/bash
mkdir -p /srv/db && echo "fake orders DB answering on 5432 (lab 2.7)" > /srv/db/index.html
systemd-run --unit=fake-db python3 -m http.server 5432 --directory /srv/db'

WEB=$(aws ec2 run-instances --image-id "$AMI" --instance-type "$INSTANCE_TYPE" --subnet-id "$PUB" \
  --security-group-ids "$SG_WEB" --associate-public-ip-address --iam-instance-profile Name="$ROLE" \
  --metadata-options HttpTokens=required --user-data "$WEB_UD" \
  --tag-specifications "$(tags instance ${TAG_PROJECT}-web)" --query 'Instances[0].InstanceId' --output text)
DB=$(aws ec2 run-instances --image-id "$AMI" --instance-type "$INSTANCE_TYPE" --subnet-id "$DATA" \
  --private-ip-address 10.0.64.10 --security-group-ids "$SG_DB" --no-associate-public-ip-address \
  --metadata-options HttpTokens=required --user-data "$DB_UD" \
  --tag-specifications "$(tags instance ${TAG_PROJECT}-db)" --query 'Instances[0].InstanceId' --output text)
save INST_WEB "$WEB"; save INST_DB "$DB"; save DB_IP 10.0.64.10
aws ec2 wait instance-running --instance-ids "$WEB" "$DB"

WEB_IP=$(aws ec2 describe-instances --instance-ids "$WEB" --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)
WEB_ENI=$(aws ec2 describe-instances --instance-ids "$WEB" --query 'Reservations[0].Instances[0].NetworkInterfaces[0].NetworkInterfaceId' --output text)
DB_ENI=$(aws ec2 describe-instances --instance-ids "$DB" --query 'Reservations[0].Instances[0].NetworkInterfaces[0].NetworkInterfaceId' --output text)
save WEB_PUBLIC_IP "$WEB_IP"; save ENI_WEB "$WEB_ENI"; save ENI_DB "$DB_ENI"

cat <<MSG

✅ Lab 2.7 base is ready (state in $STATE_FILE)
   VPC $VPC · web $WEB ($WEB_IP) in sg-web $SG_WEB · db $DB (10.0.64.10) in sg-db $SG_DB
Next:
   curl -m 5 http://$WEB_IP/            # from your laptop (wait ~1 minute for boot)
   ./test-from-web.sh                  # web -> db:5432 via SSM Run Command
MSG
# Expected:
#   curl prints "ShopFast web OK (lab 2.7)"
#   test-from-web.sh prints "fake orders DB answering on 5432 (lab 2.7)"
