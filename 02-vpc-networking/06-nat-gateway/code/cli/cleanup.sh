#!/usr/bin/env bash
# Delete EVERYTHING tagged Project=shopfast-lab26, in the right order:
#   1. NAT gateways (and wait until "deleted")  2. release Elastic IPs (deleting a NAT does NOT release its EIP)
#   3. terminate EC2 instances                   4. IAM role + instance profile
#   5. IGW, subnets, route tables, security group, VPC
# Safe to run more than once.
set -uo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab26"
F="Name=tag:Project,Values=$TAG_PROJECT"
ROLE="${TAG_PROJECT}-ssm-role"

# 1. NAT gateways
NATS=$(aws ec2 describe-nat-gateways --filter "$F" "Name=state,Values=pending,available,failed" \
  --query 'NatGateways[].NatGatewayId' --output text)
for n in $NATS; do echo "Deleting NAT $n"; aws ec2 delete-nat-gateway --nat-gateway-id "$n" >/dev/null; done
[[ -n "$NATS" ]] && { echo "Waiting for NAT gateways to finish deleting (a few minutes)..."; aws ec2 wait nat-gateway-deleted --nat-gateway-ids $NATS; }

# 2. Elastic IPs (billed $0.005/hour while allocated)
for a in $(aws ec2 describe-addresses --filters "$F" --query 'Addresses[].AllocationId' --output text); do
  echo "Releasing EIP $a"; aws ec2 release-address --allocation-id "$a"
done

# 3. Instances
INSTS=$(aws ec2 describe-instances --filters "$F" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].InstanceId' --output text)
[[ -n "$INSTS" ]] && { echo "Terminating $INSTS"; aws ec2 terminate-instances --instance-ids $INSTS >/dev/null; aws ec2 wait instance-terminated --instance-ids $INSTS; }

# 4. IAM
aws iam remove-role-from-instance-profile --instance-profile-name "$ROLE" --role-name "$ROLE" 2>/dev/null
aws iam delete-instance-profile --instance-profile-name "$ROLE" 2>/dev/null
aws iam detach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore 2>/dev/null
aws iam delete-role --role-name "$ROLE" 2>/dev/null && echo "Deleted IAM role $ROLE"

# 5. Network
for VPC in $(aws ec2 describe-vpcs --filters "$F" --query 'Vpcs[].VpcId' --output text); do
  for igw in $(aws ec2 describe-internet-gateways --filters "Name=attachment.vpc-id,Values=$VPC" --query 'InternetGateways[].InternetGatewayId' --output text); do
    aws ec2 detach-internet-gateway --internet-gateway-id "$igw" --vpc-id "$VPC"; aws ec2 delete-internet-gateway --internet-gateway-id "$igw"
  done
  for s in $(aws ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC" --query 'Subnets[].SubnetId' --output text); do
    aws ec2 delete-subnet --subnet-id "$s"; done
  for rt in $(aws ec2 describe-route-tables --filters "Name=vpc-id,Values=$VPC" --query 'RouteTables[?Associations[0].Main!=`true`].RouteTableId' --output text); do
    aws ec2 delete-route-table --route-table-id "$rt"; done
  for sg in $(aws ec2 describe-security-groups --filters "Name=vpc-id,Values=$VPC" --query 'SecurityGroups[?GroupName!=`default`].GroupId' --output text); do
    aws ec2 delete-security-group --group-id "$sg"; done
  # The VPC may refuse for a minute while ENIs from the NAT/instances finish deleting: retry.
  for i in 1 2 3 4 5 6; do
    aws ec2 delete-vpc --vpc-id "$VPC" 2>/dev/null && { echo "Deleted VPC $VPC"; break; }
    echo "VPC still has dependencies (NAT/ENIs finishing). Retry $i/6 in 30s..."; sleep 30
  done
done
rm -f "$(dirname "$0")/.lab26.env"
echo "✅ Cleanup finished. Check: aws ec2 describe-addresses --filters $F  (expected: empty)"
