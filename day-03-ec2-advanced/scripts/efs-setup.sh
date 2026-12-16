#!/usr/bin/env bash
# Day 4 - Build the shared warehouse at the depot (EFS) with a door (mount target) in every AZ.
# The door's guard (city-efs-sg) lets in NFS (port 2049) only from cars wearing city-day4-sg.
#
# Usage: bash efs-setup.sh          then, inside each car: bash mount-efs.sh <fs-id>
# Cost: EFS Standard about 0.30 USD per GB-month, billed on what you store. A few KB for a lab
#       costs nothing noticeable. Run cleanup.sh at the end (deletes mount targets and the file system).
set -euo pipefail
R=${AWS_REGION:-$(aws configure get region || true)}; R=${R:-us-east-1}
TAGS="{Key=Project,Value=day04-city}"
VPC=$(aws ec2 describe-vpcs --region "$R" --filters Name=is-default,Values=true --query "Vpcs[0].VpcId" --output text)
CAR_SG=$(aws ec2 describe-security-groups --region "$R" --filters Name=group-name,Values=city-day4-sg \
  Name=vpc-id,Values="$VPC" --query "SecurityGroups[0].GroupId" --output text)
[[ "$CAR_SG" == "None" ]] && { echo "Run launch-lab-cars.sh first (it creates city-day4-sg)." >&2; exit 1; }

EFS_SG=$(aws ec2 describe-security-groups --region "$R" --filters Name=group-name,Values=city-efs-sg \
  Name=vpc-id,Values="$VPC" --query "SecurityGroups[0].GroupId" --output text)
if [[ "$EFS_SG" == "None" ]]; then
  EFS_SG=$(aws ec2 create-security-group --region "$R" --group-name city-efs-sg --vpc-id "$VPC" \
    --description "Day 4 EFS mount targets: NFS from city-day4-sg only" \
    --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=city-efs-sg},$TAGS]" \
    --query GroupId --output text)
  aws ec2 authorize-security-group-ingress --region "$R" --group-id "$EFS_SG" \
    --ip-permissions "IpProtocol=tcp,FromPort=2049,ToPort=2049,UserIdGroupPairs=[{GroupId=$CAR_SG,Description=\"NFS from lab cars\"}]" >/dev/null
  echo "Guard for the warehouse: $EFS_SG (port 2049 from $CAR_SG)"
fi

FS=$(aws efs describe-file-systems --region "$R" \
  --query "FileSystems[?Tags[?Key=='Name' && Value=='city-warehouse']]|[0].FileSystemId" --output text)
if [[ "$FS" == "None" ]]; then
  FS=$(aws efs create-file-system --region "$R" --encrypted \
    --performance-mode generalPurpose --throughput-mode elastic \
    --tags Key=Name,Value=city-warehouse Key=Project,Value=day04-city \
    --query FileSystemId --output text)
  echo "Created file system $FS (Regional, encrypted, Elastic throughput). Waiting until available..."
  until [[ "$(aws efs describe-file-systems --region "$R" --file-system-id "$FS" \
          --query 'FileSystems[0].LifeCycleState' --output text)" == "available" ]]; do sleep 5; done
  # Move files not read for 30 days to Infrequent Access: the cheaper back room.
  aws efs put-lifecycle-configuration --region "$R" --file-system-id "$FS" \
    --lifecycle-policies TransitionToIA=AFTER_30_DAYS >/dev/null
fi

for SUBNET in $(aws ec2 describe-subnets --region "$R" --filters Name=vpc-id,Values="$VPC" \
                  Name=default-for-az,Values=true --query "Subnets[].SubnetId" --output text); do
  if aws efs create-mount-target --region "$R" --file-system-id "$FS" --subnet-id "$SUBNET" \
       --security-groups "$EFS_SG" >/dev/null 2>&1; then
    echo "Door (mount target) added in subnet $SUBNET"
  fi
done
echo
aws efs describe-mount-targets --region "$R" --file-system-id "$FS" --output table \
  --query "MountTargets[].{AZ:AvailabilityZoneName,IP:IpAddress,State:LifeCycleState,ENI:NetworkInterfaceId}"
echo "Mount targets take 1-2 minutes to become 'available'."
echo "Inside each car:  bash mount-efs.sh $FS"
