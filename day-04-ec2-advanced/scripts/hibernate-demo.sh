#!/usr/bin/env bash
# Day 4 - Pause the car with the engine warm (hibernate) and compare with a normal stop.
#
# Usage:
#   bash hibernate-demo.sh launch     # city-sleeper: hibernation on, encrypted 10 GiB gp3 root
#   bash hibernate-demo.sh check      # is hibernation configured? root encrypted?
#   bash hibernate-demo.sh hibernate  # stop WITH hibernate, time it
#   bash hibernate-demo.sh stop       # normal stop (RAM lost), for comparison
#   bash hibernate-demo.sh start      # start again, time until running
# Inside the car (Instance Connect), before and after: uptime ; cat /dev/shm/note.txt
# Cost: t3.micro (free tier eligible in most accounts) + a 10 GiB gp3 root (~0.8 USD/month).
# Note: a newly launched instance needs a few minutes before it can hibernate
#       (the hibernation agent must finish setting up). If AWS says it isn't ready, wait and retry.
set -euo pipefail
cd "$(dirname "$0")"
R=${AWS_REGION:-$(aws configure get region || true)}; R=${R:-us-east-1}
sleeper_id() { aws ec2 describe-instances --region "$R" --filters Name=tag:Name,Values=city-sleeper \
         Name=instance-state-name,Values=pending,running,stopping,stopped \
         --query "Reservations[0].Instances[0].InstanceId" --output text; }
timer() { local s=$(date +%s); "$@"; echo "  took $(( $(date +%s) - s )) s"; }

case "${1:-check}" in
launch)    NAME=city-sleeper HIBERNATE=yes bash launch-lab-cars.sh ;;
check)
  ID=$(sleeper_id)
  aws ec2 describe-instances --region "$R" --instance-ids "$ID" --output table \
    --query "Reservations[0].Instances[0].{Id:InstanceId,State:State.Name,Type:InstanceType,Hibernation:HibernationOptions.Configured,Root:RootDeviceName}"
  aws ec2 describe-volumes --region "$R" --filters Name=attachment.instance-id,Values="$ID" --output table \
    --query "Volumes[].{Vol:VolumeId,GiB:Size,Type:VolumeType,Encrypted:Encrypted}" ;;
hibernate)
  ID=$(sleeper_id); echo "Hibernating $ID (RAM -> root EBS)..."
  aws ec2 stop-instances --region "$R" --instance-ids "$ID" --hibernate >/dev/null
  timer aws ec2 wait instance-stopped --region "$R" --instance-ids "$ID"
  aws ec2 describe-instances --region "$R" --instance-ids "$ID" \
    --query "Reservations[0].Instances[0].StateReason.Message" --output text ;;
stop)
  ID=$(sleeper_id); echo "Normal stop of $ID (RAM is lost)..."
  aws ec2 stop-instances --region "$R" --instance-ids "$ID" >/dev/null
  timer aws ec2 wait instance-stopped --region "$R" --instance-ids "$ID" ;;
start)
  ID=$(sleeper_id); echo "Starting $ID..."
  aws ec2 start-instances --region "$R" --instance-ids "$ID" >/dev/null
  timer aws ec2 wait instance-running --region "$R" --instance-ids "$ID"
  echo "Connect and run: uptime ; cat /dev/shm/note.txt" ;;
*) echo "Unknown command $1" >&2; exit 1 ;;
esac
