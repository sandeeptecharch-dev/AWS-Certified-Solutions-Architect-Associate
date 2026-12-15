#!/usr/bin/env bash
# Day 4 - Rent the lab cars (used by every lab today).
# City analogy: book small hatchbacks in chosen districts (AZs), with a guard that only
# lets the EC2 Instance Connect service in on port 22.
#
# Usage:
#   bash launch-lab-cars.sh                          # city-car-a in the 1st AZ
#   NAME=city-car-b bash launch-lab-cars.sh          # second car, same AZ (ENI failover)
#   NAME=city-car-c AZ_INDEX=1 bash launch-lab-cars.sh   # a car in the 2nd AZ (EFS)
#   NAME=city-sleeper HIBERNATE=yes bash launch-lab-cars.sh   # hibernation enabled (Lab 4)
#   NAME=city-spread-1 PLACEMENT_GROUP=city-pg-spread bash launch-lab-cars.sh
#
# Env vars (all optional):
#   NAME             Name tag                     (default city-car-a)
#   AZ_INDEX         0 = first AZ, 1 = second...  (default 0)
#   INSTANCE_TYPE                                 (default t3.micro)
#   HIBERNATE        yes = hibernation + encrypted 10 GiB gp3 root
#   PLACEMENT_GROUP  name of an existing placement group
# Needs: AWS CLI v2, ec2:*, ssm:GetParameter. CloudShell works.
# Cost: t3.micro is free tier eligible in most accounts, otherwise about 1 US cent per hour,
#       plus the public IPv4 charge (about 0.5 cent per hour). Run cleanup.sh at the end.
set -euo pipefail

R=${AWS_REGION:-$(aws configure get region || true)}; R=${R:-us-east-1}
NAME=${NAME:-city-car-a}
AZ_INDEX=${AZ_INDEX:-0}
TYPE=${INSTANCE_TYPE:-t3.micro}
SG_NAME=city-day4-sg
TAGS="{Key=Project,Value=day04-city}"

AMI=$(aws ssm get-parameter --region "$R" \
  --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value --output text)
VPC=$(aws ec2 describe-vpcs --region "$R" --filters Name=is-default,Values=true \
  --query "Vpcs[0].VpcId" --output text)
[[ "$VPC" == "None" ]] && { echo "No default VPC. Create one: aws ec2 create-default-vpc" >&2; exit 1; }

# Default subnets sorted by AZ name, pick the one at AZ_INDEX.
read -r SUBNET AZ < <(aws ec2 describe-subnets --region "$R" \
  --filters Name=vpc-id,Values="$VPC" Name=default-for-az,Values=true \
  --query "sort_by(Subnets,&AvailabilityZone)[$AZ_INDEX].[SubnetId,AvailabilityZone]" --output text)

SG=$(aws ec2 describe-security-groups --region "$R" \
  --filters Name=group-name,Values=$SG_NAME Name=vpc-id,Values="$VPC" \
  --query "SecurityGroups[0].GroupId" --output text)
if [[ "$SG" == "None" ]]; then
  SG=$(aws ec2 create-security-group --region "$R" --group-name $SG_NAME --vpc-id "$VPC" \
    --description "Day 4 lab cars: SSH from EC2 Instance Connect only" \
    --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$SG_NAME},$TAGS]" \
    --query GroupId --output text)
  PL=$(aws ec2 describe-managed-prefix-lists --region "$R" \
    --filters Name=prefix-list-name,Values="com.amazonaws.$R.ec2-instance-connect" \
    --query "PrefixLists[0].PrefixListId" --output text)
  aws ec2 authorize-security-group-ingress --region "$R" --group-id "$SG" \
    --ip-permissions "IpProtocol=tcp,FromPort=22,ToPort=22,PrefixListIds=[{PrefixListId=$PL,Description=\"EC2 Instance Connect\"}]" >/dev/null
  echo "Created guard  : $SG ($SG_NAME)"
fi

ARGS=(--region "$R" --image-id "$AMI" --instance-type "$TYPE" --subnet-id "$SUBNET"
      --security-group-ids "$SG" --associate-public-ip-address
      --metadata-options "HttpTokens=required,HttpEndpoint=enabled,InstanceMetadataTags=enabled"
      --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$NAME},$TAGS]" "ResourceType=volume,Tags=[{Key=Name,Value=$NAME-root},$TAGS]"
      --query "Instances[0].InstanceId" --output text)
if [[ "${HIBERNATE:-}" == "yes" ]]; then
  ROOT=$(aws ec2 describe-images --region "$R" --image-ids "$AMI" --query "Images[0].RootDeviceName" --output text)
  ARGS+=(--hibernation-options Configured=true
         --block-device-mappings "DeviceName=$ROOT,Ebs={VolumeSize=10,VolumeType=gp3,Encrypted=true,DeleteOnTermination=true}")
fi
[[ -n "${PLACEMENT_GROUP:-}" ]] && ARGS+=(--placement "GroupName=$PLACEMENT_GROUP")

ID=$(aws ec2 run-instances "${ARGS[@]}")
echo "Launching      : $ID ($NAME) in $AZ, subnet $SUBNET"
aws ec2 wait instance-running --region "$R" --instance-ids "$ID"
aws ec2 describe-instances --region "$R" --instance-ids "$ID" --output table \
  --query "Reservations[0].Instances[0].{Id:InstanceId,AZ:Placement.AvailabilityZone,PublicIP:PublicIpAddress,PrivateIP:PrivateIpAddress,Hibernation:HibernationOptions.Configured}"
echo "Connect: EC2 console -> select $NAME -> Connect -> EC2 Instance Connect"
