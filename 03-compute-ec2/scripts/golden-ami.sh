#!/usr/bin/env bash
# Day 3 - Bake a golden AMI from a configured instance (Lab 4).
# City analogy: send a perfectly fitted car back to the factory and say
# "make every new car exactly like this one".
#
# Usage: bash golden-ami.sh <instance-id> [ami-name]
#   e.g. bash golden-ami.sh i-0abc123 city-golden-web-v1
# What it does: create-image (with reboot, for a consistent disk), waits until
# the AMI is "available", tags the AMI and its snapshots with Project=day03-city.
# Cost: you pay for the EBS snapshot storage (a few cents per month for 8 GiB)
#       until you run cleanup.sh.
set -euo pipefail

ID=${1:?Usage: golden-ami.sh <instance-id> [ami-name]}
NAME=${2:-city-golden-web-$(date +%Y%m%d-%H%M)}

echo "Baking $NAME from $ID (the instance reboots once)..."
AMI=$(aws ec2 create-image --instance-id "$ID" --name "$NAME" \
  --description "Day 3 golden AMI: Amazon Linux 2023 + httpd baked in" \
  --tag-specifications \
    "ResourceType=image,Tags=[{Key=Name,Value=$NAME},{Key=Project,Value=day03-city}]" \
    "ResourceType=snapshot,Tags=[{Key=Name,Value=$NAME},{Key=Project,Value=day03-city}]" \
  --query ImageId --output text)
echo "AMI           : $AMI (pending)"
START=$(date +%s)
aws ec2 wait image-available --image-ids "$AMI"
echo "Available after $(( $(date +%s) - START )) s"
aws ec2 describe-images --image-ids "$AMI" --query \
  "Images[0].{AMI:ImageId,Name:Name,State:State,Arch:Architecture,Snapshots:BlockDeviceMappings[].Ebs.SnapshotId,Encrypted:BlockDeviceMappings[0].Ebs.Encrypted}" \
  --output table
echo
echo "Next: AMI_ID=$AMI NAME=city-golden-1 USER_DATA=none bash launch-web-server.sh"
