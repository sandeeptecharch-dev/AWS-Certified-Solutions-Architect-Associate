#!/usr/bin/env bash
# Delete EVERYTHING tagged Project=shopfast-lab28, in the right order:
#   1. VPC endpoints (interface ones bill every hour!) and wait until they are gone
#   2. terminate EC2 instances          3. empty + delete the lab bucket(s)
#   4. IAM role + instance profile       5. security groups, subnets, route tables, VPC
# Safe to run more than once.
set -uo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab28"
F="Name=tag:Project,Values=$TAG_PROJECT"
ROLE="${TAG_PROJECT}-ssm-role"

# 1. Endpoints
EPS=$(aws ec2 describe-vpc-endpoints --filters "$F" --query 'VpcEndpoints[?State!=`deleted`].VpcEndpointId' --output text)
if [[ -n "$EPS" ]]; then
  echo "Deleting endpoints: $EPS"
  aws ec2 delete-vpc-endpoints --vpc-endpoint-ids $EPS >/dev/null
  for _ in $(seq 1 30); do
    LEFT=$(aws ec2 describe-vpc-endpoints --filters "$F" --query 'VpcEndpoints[?State!=`deleted`].VpcEndpointId' --output text)
    [[ -z "$LEFT" ]] && break
    echo "  still deleting: $LEFT"; sleep 10
  done
fi

# 2. Instances
INSTS=$(aws ec2 describe-instances --filters "$F" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].InstanceId' --output text)
[[ -n "$INSTS" ]] && { echo "Terminating $INSTS"; aws ec2 terminate-instances --instance-ids $INSTS >/dev/null; aws ec2 wait instance-terminated --instance-ids $INSTS; }

# 3. Buckets created by create-demo-vpc.sh (name starts with the project tag)
for b in $(aws s3api list-buckets --query "Buckets[?starts_with(Name, \`${TAG_PROJECT}-\`)].Name" --output text); do
  echo "Emptying and deleting bucket $b"; aws s3 rb "s3://$b" --force >/dev/null
done

# 4. IAM
aws iam remove-role-from-instance-profile --instance-profile-name "$ROLE" --role-name "$ROLE" 2>/dev/null
aws iam delete-instance-profile --instance-profile-name "$ROLE" 2>/dev/null
aws iam detach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore 2>/dev/null
aws iam delete-role-policy --role-name "$ROLE" --policy-name read-lab-bucket 2>/dev/null
aws iam delete-role --role-name "$ROLE" 2>/dev/null && echo "Deleted IAM role $ROLE"

# 5. Network
for VPC in $(aws ec2 describe-vpcs --filters "$F" --query 'Vpcs[].VpcId' --output text); do
  for s in $(aws ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC" --query 'Subnets[].SubnetId' --output text); do
    aws ec2 delete-subnet --subnet-id "$s"; done
  for rt in $(aws ec2 describe-route-tables --filters "Name=vpc-id,Values=$VPC" --query 'RouteTables[?Associations[0].Main!=`true`].RouteTableId' --output text); do
    aws ec2 delete-route-table --route-table-id "$rt"; done
  for sg in $(aws ec2 describe-security-groups --filters "Name=vpc-id,Values=$VPC" --query 'SecurityGroups[?GroupName!=`default`].GroupId' --output text); do
    aws ec2 delete-security-group --group-id "$sg"; done
  # Endpoint ENIs can take a minute to disappear: retry.
  for i in 1 2 3 4 5 6; do
    aws ec2 delete-vpc --vpc-id "$VPC" 2>/dev/null && { echo "Deleted VPC $VPC"; break; }
    echo "VPC still has dependencies (endpoint ENIs finishing). Retry $i/6 in 30s..."; sleep 30
  done
done
rm -f "$(dirname "$0")/.lab28.env"
echo "✅ Cleanup finished. Check: aws ec2 describe-vpc-endpoints --filters $F --query 'VpcEndpoints[].State'"
echo "   Expected: [] (or only \"deleted\")"
