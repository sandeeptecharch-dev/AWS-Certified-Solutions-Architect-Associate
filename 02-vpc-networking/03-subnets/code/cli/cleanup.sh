#!/usr/bin/env bash
# Delete everything created by create-subnets.sh (found by tag Project=shopfast-lab23).
set -euo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="${TAG_PROJECT:-shopfast-lab23}"

for VPC_ID in $(aws ec2 describe-vpcs --filters Name=tag:Project,Values="$TAG_PROJECT" --query 'Vpcs[].VpcId' --output text); do
  for s in $(aws ec2 describe-subnets --filters Name=vpc-id,Values="$VPC_ID" --query 'Subnets[].SubnetId' --output text); do
    aws ec2 delete-subnet --subnet-id "$s" && echo "deleted subnet $s"
  done
  aws ec2 delete-vpc --vpc-id "$VPC_ID" && echo "deleted vpc $VPC_ID"
done
echo "Cleanup finished."
