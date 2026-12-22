#!/usr/bin/env bash
# Lab 3 (11.5): one REAL GuardDuty finding, made safely.
#   A t3.micro in a private VPC (no internet gateway, no NAT, no public IP, no inbound rule) asks the
#   VPC's DNS resolver for guarddutyc2activityb.com, a test domain AWS documents for this purpose.
#   GuardDuty reports Backdoor:EC2/C&CActivity.B!DNS (High). Nothing ever leaves the VPC.
# 💰 COST: t3.micro ~$0.0112/hour (free tier may cover it) + 8 GB gp3 disk, cents.
# ⚠️ Use your own lab account. In a company account, tell the security team first.
set -euo pipefail

CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab115.env"
[ -f "$STATE_FILE" ] || { echo "Run ./guardduty-lab.sh first."; exit 1; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION
[ -z "${INSTANCE:-}" ] || { echo "Instance $INSTANCE already exists. Run ./cleanup.sh first."; exit 1; }
TAG="shopfast-lab115"
tagspec() { echo "ResourceType=$1,Tags=[{Key=Project,Value=$TAG},{Key=Name,Value=$TAG-$2}]"; }

echo "1/4 Private VPC 10.115.0.0/24 with one subnet and no way out"
VPC=$(aws ec2 create-vpc --cidr-block 10.115.0.0/24 --tag-specifications "$(tagspec vpc order-export)" \
  --query Vpc.VpcId --output text)
echo "VPC=$VPC" >> "$STATE_FILE"
SUBNET=$(aws ec2 create-subnet --vpc-id "$VPC" --cidr-block 10.115.0.0/26 \
  --tag-specifications "$(tagspec subnet order-export)" --query Subnet.SubnetId --output text)
echo "SUBNET=$SUBNET" >> "$STATE_FILE"

echo "2/4 Two security groups: app (default outbound) and quarantine (no rules at all)"
APP_SG=$(aws ec2 create-security-group --group-name "$TAG-app" --description "Lab app, no inbound" \
  --vpc-id "$VPC" --tag-specifications "$(tagspec security-group app)" --query GroupId --output text)
echo "APP_SG=$APP_SG" >> "$STATE_FILE"
QUARANTINE_SG=$(aws ec2 create-security-group --group-name "$TAG-quarantine" --description "No traffic in or out" \
  --vpc-id "$VPC" --tag-specifications "$(tagspec security-group quarantine)" --query GroupId --output text)
echo "QUARANTINE_SG=$QUARANTINE_SG" >> "$STATE_FILE"
aws ec2 revoke-security-group-egress --group-id "$QUARANTINE_SG" \
  --ip-permissions 'IpProtocol=-1,IpRanges=[{CidrIp=0.0.0.0/0}]' >/dev/null

echo "3/4 t3.micro that looks up the test domain every 30 seconds"
USER_DATA='#!/bin/bash
while true; do getent hosts guarddutyc2activityb.com; sleep 30; done &'
INSTANCE=$(aws ec2 run-instances --instance-type t3.micro --subnet-id "$SUBNET" --security-group-ids "$APP_SG" \
  --image-id resolve:ssm:/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --metadata-options HttpTokens=required,HttpPutResponseHopLimit=1 \
  --user-data "$USER_DATA" --no-associate-public-ip-address \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Project,Value=$TAG},{Key=Name,Value=$TAG-order-export},{Key=AutoIsolate,Value=true}]" \
  "$(tagspec volume order-export)" --query 'Instances[0].InstanceId' --output text)
echo "INSTANCE=$INSTANCE" >> "$STATE_FILE"
aws ec2 wait instance-running --instance-ids "$INSTANCE"
echo "    Running: $INSTANCE"

echo "4/4 Now wait. GuardDuty usually needs 15 to 60 minutes for the first real finding. Check with:"
echo "    ./list-findings.sh"
echo "Then contain it:  ./isolate-instance.sh $INSTANCE"
