#!/usr/bin/env bash
# Show every VPC CIDR (primary + secondary) and how full each subnet is.
# Usage: ./list-vpc-cidrs.sh [region]        Read-only, free.
set -euo pipefail
REGION="${1:-${AWS_REGION:-ap-south-1}}"

echo "== VPC CIDR blocks in $REGION =="
aws ec2 describe-vpcs --region "$REGION" \
  --query 'Vpcs[].[VpcId, Tags[?Key==`Name`]|[0].Value, join(`, `, CidrBlockAssociationSet[].CidrBlock)]' \
  --output table
# Expected:
# |  vpc-0a1b2c3d4e5f67890 |  shopfast-dev-vpc |  10.0.0.0/16, 100.64.0.0/16 |

echo "== Subnet fill level (AvailableIpAddressCount) =="
aws ec2 describe-subnets --region "$REGION" \
  --query 'sort_by(Subnets,&AvailableIpAddressCount)[].[SubnetId, CidrBlock, AvailabilityZone, AvailableIpAddressCount]' \
  --output table
# Expected: smallest numbers first. A /24 shows at most 251, a /20 at most 4091.
