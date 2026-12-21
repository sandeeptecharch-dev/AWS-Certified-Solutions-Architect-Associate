#!/usr/bin/env bash
# Lab 1 (11.2): a server with NO SSH key and NO inbound rule that you can still fully operate.
#   - tiny VPC 10.0.0.0/16 with one public subnet (route to an internet gateway)
#   - t3.micro Amazon Linux 2023, instance profile with AmazonSSMManagedInstanceCore, IMDSv2 only
#   - security group with ZERO inbound rules (port 22 closed forever)
#   - Parameter Store: /shopfast/lab/orders-api/{LOG_LEVEL, PAYMENT_API_KEY}
#   - Run Command on the instance + a Patch Manager scan
# 💰 COST: t3.micro free tier eligible (else ~$0.0112/hour in Mumbai) + public IPv4 $0.005/hour.
#    Systems Manager features used here are free on EC2. Run ./cleanup.sh the same day.
# Everything is tagged Project=shopfast-lab112. IDs go to .lab112.env (Labs 2 and 3 reuse it).
# Prereqs: AWS CLI v2 signed in (aws configure sso); permission for EC2, IAM, SSM.
set -euo pipefail

export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab112"
STATE_FILE="$(cd "$(dirname "$0")" && pwd)/.lab112.env"
PARAM_PATH="/shopfast/lab/orders-api"
AMI="resolve:ssm:/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
tags() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$TAG_PROJECT},{Key=Environment,Value=lab}]"; }
save() { echo "$1=$2" >> "$STATE_FILE"; }

if [ -s "$STATE_FILE" ]; then
  echo "$STATE_FILE already exists. Run ./cleanup.sh first (or delete the file if the lab is gone)."; exit 1
fi
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
AZ_A=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)
save AWS_REGION "$AWS_REGION"; save ACCOUNT_ID "$ACCOUNT_ID"
echo "Account $ACCOUNT_ID, Region $AWS_REGION, AZ $AZ_A"

echo "1/7 Network: VPC + internet gateway + public subnet"
VPC=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 --tag-specifications "$(tags vpc ${TAG_PROJECT}-vpc)" \
  --query Vpc.VpcId --output text)
aws ec2 wait vpc-available --vpc-ids "$VPC"
aws ec2 modify-vpc-attribute --vpc-id "$VPC" --enable-dns-hostnames
save VPC "$VPC"
IGW=$(aws ec2 create-internet-gateway --tag-specifications "$(tags internet-gateway ${TAG_PROJECT}-igw)" \
  --query InternetGateway.InternetGatewayId --output text)
aws ec2 attach-internet-gateway --internet-gateway-id "$IGW" --vpc-id "$VPC"
save IGW "$IGW"
SUBNET=$(aws ec2 create-subnet --vpc-id "$VPC" --cidr-block 10.0.0.0/24 --availability-zone "$AZ_A" \
  --tag-specifications "$(tags subnet ${TAG_PROJECT}-public-a)" --query Subnet.SubnetId --output text)
save SUBNET "$SUBNET"
RT=$(aws ec2 create-route-table --vpc-id "$VPC" --tag-specifications "$(tags route-table ${TAG_PROJECT}-public)" \
  --query RouteTable.RouteTableId --output text)
aws ec2 create-route --route-table-id "$RT" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW" >/dev/null
aws ec2 associate-route-table --route-table-id "$RT" --subnet-id "$SUBNET" >/dev/null
save RT "$RT"

echo "2/7 Security group with NO inbound rules"
SG=$(aws ec2 create-security-group --vpc-id "$VPC" --group-name "${TAG_PROJECT}-app-sg" \
  --description "Lab 11.2: no inbound rules, managed through SSM only" \
  --tag-specifications "$(tags security-group ${TAG_PROJECT}-app-sg)" --query GroupId --output text)
save SG "$SG"

echo "3/7 IAM role + instance profile (AmazonSSMManagedInstanceCore only)"
ROLE="${TAG_PROJECT}-ssm-role"
aws iam create-role --role-name "$ROLE" --tags "Key=Project,Value=$TAG_PROJECT" \
  --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
aws iam attach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
aws iam create-instance-profile --instance-profile-name "$ROLE" >/dev/null
aws iam add-role-to-instance-profile --instance-profile-name "$ROLE" --role-name "$ROLE"
save ROLE "$ROLE"
echo "    waiting 15 s for the new instance profile to be usable..."; sleep 15

echo "4/7 Launch t3.micro: no key pair, IMDSv2 only, tag Patch Group=shopfast-al2023"
INSTANCE=$(aws ec2 run-instances --image-id "$AMI" --instance-type t3.micro \
  --subnet-id "$SUBNET" --security-group-ids "$SG" --associate-public-ip-address \
  --iam-instance-profile "Name=$ROLE" \
  --metadata-options "HttpTokens=required,HttpEndpoint=enabled" \
  --block-device-mappings 'DeviceName=/dev/xvda,Ebs={VolumeType=gp3,Encrypted=true}' \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=${TAG_PROJECT}-app},{Key=Project,Value=$TAG_PROJECT},{Key=Environment,Value=lab},{Key=Patch Group,Value=shopfast-al2023}]" \
  --query 'Instances[0].InstanceId' --output text)
save INSTANCE "$INSTANCE"
aws ec2 wait instance-running --instance-ids "$INSTANCE"
echo "    $INSTANCE running. Waiting for the SSM Agent to register (usually 1-3 minutes)..."
for _ in $(seq 1 30); do
  PING=$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$INSTANCE" \
    --query 'InstanceInformationList[0].PingStatus' --output text 2>/dev/null || true)
  [ "$PING" = "Online" ] && break
  sleep 10
done
aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$INSTANCE" \
  --query 'InstanceInformationList[0].{Id:InstanceId,Ping:PingStatus,Agent:AgentVersion,OS:PlatformName}' --output table

echo "5/7 Parameter Store: one plain setting and one SecureString"
aws ssm put-parameter --name "$PARAM_PATH/LOG_LEVEL" --type String --value INFO \
  --tags "Key=Project,Value=$TAG_PROJECT" --query Version --output text
aws ssm put-parameter --name "$PARAM_PATH/PAYMENT_API_KEY" --type SecureString \
  --value "rzp_test_LAB112_not_a_real_key" --tags "Key=Project,Value=$TAG_PROJECT" --query Version --output text
aws ssm get-parameters-by-path --path "$PARAM_PATH" --with-decryption \
  --query 'Parameters[].{Name:Name,Type:Type,Value:Value}' --output table
save PARAM_PATH "$PARAM_PATH"

echo "6/7 Run Command: what is this server doing? (no SSH involved)"
CMD=$(aws ssm send-command --instance-ids "$INSTANCE" --document-name AWS-RunShellScript \
  --comment "lab112 health check" \
  --parameters 'commands=["hostname","uptime","df -h /","sudo ss -tlnp | head -5"]' \
  --query Command.CommandId --output text)
aws ssm wait command-executed --command-id "$CMD" --instance-id "$INSTANCE" || true
aws ssm get-command-invocation --command-id "$CMD" --instance-id "$INSTANCE" \
  --query '{Status:Status,Output:StandardOutputContent}' --output text

echo "7/7 Patch Manager: scan only (no install, no reboot)"
SCAN=$(aws ssm send-command --instance-ids "$INSTANCE" --document-name AWS-RunPatchBaseline \
  --parameters 'Operation=Scan' --comment "lab112 patch scan" --query Command.CommandId --output text)
aws ssm wait command-executed --command-id "$SCAN" --instance-id "$INSTANCE" || true
aws ssm describe-instance-patch-states --instance-ids "$INSTANCE" \
  --query 'InstancePatchStates[0].{Installed:InstalledCount,Missing:MissingCount,Failed:FailedCount,Baseline:BaselineId}' --output table

echo
echo "Next: aws ssm start-session --target $INSTANCE      (needs the Session Manager plugin)"
echo "      python3 fleet_check.py --region $AWS_REGION   (which servers are NOT managed?)"
echo "State saved in $STATE_FILE. Keep the lab for Labs 2 and 3, then run the cleanups (03 → 02 → 01)."
