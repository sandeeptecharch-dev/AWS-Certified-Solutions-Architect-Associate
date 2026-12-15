#!/usr/bin/env bash
# Day 3 - Launch a web server from the CLI (Lab 1, Part B and Lab 4).
# City analogy: phone the rental garage and book a car in one call:
# model (type), factory build (AMI), guard (security group), valet checklist (user data).
#
# Usage:
#   bash launch-web-server.sh                                   # AL2023 + web-server user data
#   NAME=city-golden AMI_ID=ami-0123 USER_DATA=../user-data/golden-boot.sh bash launch-web-server.sh
#   USER_DATA=none AMI_ID=ami-0123 bash launch-web-server.sh   # launch with no user data
#
# Env vars (all optional):
#   NAME           Name tag                (default city-web-1)
#   INSTANCE_TYPE  car model               (default t3.micro)
#   AMI_ID         factory build           (default: latest Amazon Linux 2023 via SSM)
#   USER_DATA      path or "none"          (default ../user-data/web-server-al2023.sh)
#   SG_NAME        security group name     (default city-web-sg)
#   KEY_NAME       existing key pair name  (default: none, use EC2 Instance Connect)
# Needs: AWS CLI v2, ec2:* and ssm:GetParameter. CloudShell works.
# Cost: t3.micro is free-tier eligible in most accounts; otherwise about 1 US cent per hour,
#       plus the public IPv4 address charge. Run cleanup.sh when done.
set -euo pipefail
cd "$(dirname "$0")"

REGION=${AWS_REGION:-$(aws configure get region || true)}
REGION=${REGION:-us-east-1}
NAME=${NAME:-city-web-1}
INSTANCE_TYPE=${INSTANCE_TYPE:-t3.micro}
USER_DATA=${USER_DATA:-../user-data/web-server-al2023.sh}
SG_NAME=${SG_NAME:-city-web-sg}
TAG=Project=day03-city

if [[ -z "${AMI_ID:-}" ]]; then
  AMI_ID=$(aws ssm get-parameter --region "$REGION" \
    --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
    --query Parameter.Value --output text)
fi
echo "Region        : $REGION"
echo "AMI           : $AMI_ID"
echo "Instance type : $INSTANCE_TYPE"

VPC_ID=$(aws ec2 describe-vpcs --region "$REGION" --filters Name=is-default,Values=true \
  --query "Vpcs[0].VpcId" --output text)
if [[ "$VPC_ID" == "None" ]]; then
  echo "No default VPC in $REGION. Create one: aws ec2 create-default-vpc" >&2; exit 1
fi

# Security group: reuse if it exists, otherwise create it.
SG_ID=$(aws ec2 describe-security-groups --region "$REGION" \
  --filters Name=group-name,Values="$SG_NAME" Name=vpc-id,Values="$VPC_ID" \
  --query "SecurityGroups[0].GroupId" --output text)
if [[ "$SG_ID" == "None" ]]; then
  SG_ID=$(aws ec2 create-security-group --region "$REGION" --group-name "$SG_NAME" \
    --description "Day 3 web server: HTTP from anywhere, SSH from EC2 Instance Connect" \
    --vpc-id "$VPC_ID" \
    --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$SG_NAME},{Key=Project,Value=day03-city}]" \
    --query GroupId --output text)
  aws ec2 authorize-security-group-ingress --region "$REGION" --group-id "$SG_ID" \
    --ip-permissions 'IpProtocol=tcp,FromPort=80,ToPort=80,IpRanges=[{CidrIp=0.0.0.0/0,Description="HTTP from anywhere"}]' >/dev/null
  # SSH only from the EC2 Instance Connect service, not the whole internet.
  PL=$(aws ec2 describe-managed-prefix-lists --region "$REGION" \
    --filters Name=prefix-list-name,Values="com.amazonaws.$REGION.ec2-instance-connect" \
    --query "PrefixLists[0].PrefixListId" --output text)
  if [[ "$PL" != "None" ]]; then
    aws ec2 authorize-security-group-ingress --region "$REGION" --group-id "$SG_ID" \
      --ip-permissions "IpProtocol=tcp,FromPort=22,ToPort=22,PrefixListIds=[{PrefixListId=$PL,Description=\"EC2 Instance Connect\"}]" >/dev/null
  fi
  echo "Created SG    : $SG_ID ($SG_NAME)"
else
  echo "Reusing SG    : $SG_ID ($SG_NAME)"
fi

ARGS=(--region "$REGION" --image-id "$AMI_ID" --instance-type "$INSTANCE_TYPE"
      --security-group-ids "$SG_ID" --associate-public-ip-address
      --metadata-options "HttpTokens=required,HttpEndpoint=enabled"
      --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$NAME},{Key=Project,Value=day03-city}]"
      --query "Instances[0].InstanceId" --output text)
[[ "$USER_DATA" != "none" ]] && ARGS+=(--user-data "file://$USER_DATA")
[[ -n "${KEY_NAME:-}" ]] && ARGS+=(--key-name "$KEY_NAME")

# Default VPC: pick its first default subnet so --associate-public-ip-address works.
SUBNET=$(aws ec2 describe-subnets --region "$REGION" \
  --filters Name=vpc-id,Values="$VPC_ID" Name=default-for-az,Values=true \
  --query "Subnets[0].SubnetId" --output text)
ARGS+=(--subnet-id "$SUBNET")

START=$(date +%s)
ID=$(aws ec2 run-instances "${ARGS[@]}")
echo "Instance      : $ID ($NAME) launching..."
aws ec2 wait instance-running --region "$REGION" --instance-ids "$ID"
IP=$(aws ec2 describe-instances --region "$REGION" --instance-ids "$ID" \
  --query "Reservations[0].Instances[0].PublicIpAddress" --output text)
echo "Running after : $(( $(date +%s) - START )) s"
echo "Public IP     : $IP"
echo
echo "Waiting for the web page (user data may still be installing packages)..."
for i in $(seq 1 40); do
  if curl -s -m 3 "http://$IP" >/dev/null; then
    echo "Web page up after $(( $(date +%s) - START )) s since launch:  http://$IP"
    exit 0
  fi
  sleep 5
done
echo "No answer yet on http://$IP . Check: security group port 80, and /var/log/cloud-init-output.log"
