#!/usr/bin/env bash
# Day 4 - Number plate + SIM card failover.
# City analogy: car A carries a spare SIM card (ENI) with its own private number and your
# personalised number plate (Elastic IP). Car A breaks down: pull the SIM out and slot it
# into car B in the SAME district (AZ). Callers keep dialling the same numbers.
#
# Usage:
#   bash eip-eni-failover.sh setup      # ENI in car A's subnet + EIP on it, attach to car A
#   bash eip-eni-failover.sh failover   # detach from car A, attach to car B (same AZ)
#   bash eip-eni-failover.sh show
# Needs: city-car-a and city-car-b running in the SAME AZ (launch-lab-cars.sh, AZ_INDEX=0 for both).
# Cost: an Elastic IP costs about 0.5 US cent per hour, attached or not. ENIs are free.
set -euo pipefail
R=${AWS_REGION:-$(aws configure get region || true)}; R=${R:-us-east-1}
TAGS="{Key=Project,Value=day04-city}"
car() { aws ec2 describe-instances --region "$R" --filters Name=tag:Name,Values="$1" \
          Name=instance-state-name,Values=running \
          --query "Reservations[0].Instances[0].[InstanceId,SubnetId,Placement.AvailabilityZone,SecurityGroups[0].GroupId]" --output text; }
eni() { aws ec2 describe-network-interfaces --region "$R" --filters Name=tag:Name,Values=city-sim \
          --query "NetworkInterfaces[0].NetworkInterfaceId" --output text; }

case "${1:-show}" in
setup)
  read -r A SUBNET AZ SG < <(car city-car-a)
  ENI=$(aws ec2 create-network-interface --region "$R" --subnet-id "$SUBNET" --groups "$SG" \
    --description "Day 4 spare SIM card" \
    --tag-specifications "ResourceType=network-interface,Tags=[{Key=Name,Value=city-sim},$TAGS]" \
    --query NetworkInterface.NetworkInterfaceId --output text)
  echo "SIM card (ENI) $ENI created in $AZ"
  ALLOC=$(aws ec2 allocate-address --region "$R" --domain vpc \
    --tag-specifications "ResourceType=elastic-ip,Tags=[{Key=Name,Value=city-plate},$TAGS]" \
    --query AllocationId --output text)
  aws ec2 associate-address --region "$R" --allocation-id "$ALLOC" --network-interface-id "$ENI" >/dev/null
  aws ec2 attach-network-interface --region "$R" --network-interface-id "$ENI" --instance-id "$A" --device-index 1 >/dev/null
  echo "Number plate (EIP) $ALLOC on the SIM, SIM slotted into city-car-a ($A) as eth1" ;;
failover)
  read -r B _ AZB _ < <(car city-car-b)
  ENI=$(eni)
  ATT=$(aws ec2 describe-network-interfaces --region "$R" --network-interface-ids "$ENI" \
    --query "NetworkInterfaces[0].Attachment.AttachmentId" --output text)
  if [[ "$ATT" != "None" ]]; then
    aws ec2 detach-network-interface --region "$R" --attachment-id "$ATT" --force
    aws ec2 wait network-interface-available --region "$R" --network-interface-ids "$ENI"
    echo "SIM pulled out of car A"
  fi
  START=$(date +%s)
  aws ec2 attach-network-interface --region "$R" --network-interface-id "$ENI" --instance-id "$B" --device-index 1 >/dev/null
  echo "SIM slotted into city-car-b ($B, $AZB) in $(( $(date +%s) - START )) s. Same private IP, same MAC, same EIP." ;;
show)
  aws ec2 describe-network-interfaces --region "$R" --filters Name=tag:Project,Values=day04-city --output table \
    --query "NetworkInterfaces[].{ENI:NetworkInterfaceId,AZ:AvailabilityZone,PrivateIP:PrivateIpAddress,MAC:MacAddress,EIP:Association.PublicIp,AttachedTo:Attachment.InstanceId,Status:Status}" ;;
*) echo "Unknown command $1" >&2; exit 1 ;;
esac
