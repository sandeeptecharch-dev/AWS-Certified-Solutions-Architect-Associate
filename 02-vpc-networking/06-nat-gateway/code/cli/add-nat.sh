#!/usr/bin/env bash
# Lab 2, step 2: the classic NAT lab.
#   1. Allocate an Elastic IP   2. Create "demo-nat" in the PUBLIC subnet
#   3. Add 0.0.0.0/0 -> NAT to the demo-private route table
# 💰 COSTS MONEY: NAT ~$0.056/hour + ~$0.056/GB, EIP $0.005/hour (ap-south-1). Run cleanup.sh today.
set -euo pipefail
STATE_FILE="$(dirname "$0")/.lab26.env"
# shellcheck source=/dev/null
source "$STATE_FILE"
TAG_PROJECT="shopfast-lab26"
tags() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$TAG_PROJECT},{Key=Environment,Value=dev}]"; }

# 1. Static public IP for the NAT (its "return address")
EIP_ALLOC=$(aws ec2 allocate-address --domain vpc --tag-specifications "$(tags elastic-ip demo-nat-eip)" \
  --query AllocationId --output text)
EIP=$(aws ec2 describe-addresses --allocation-ids "$EIP_ALLOC" --query 'Addresses[0].PublicIp' --output text)
echo "Elastic IP $EIP ($EIP_ALLOC)"

# 2. Zonal NAT gateway in demo-public (which already routes 0.0.0.0/0 to the IGW)
NAT_ID=$(aws ec2 create-nat-gateway --subnet-id "$PUB_SUBNET" --allocation-id "$EIP_ALLOC" \
  --connectivity-type public --tag-specifications "$(tags natgateway demo-nat)" \
  --query 'NatGateway.NatGatewayId' --output text)
echo "NAT gateway $NAT_ID creating... (usually 1-3 minutes)"
aws ec2 wait nat-gateway-available --nat-gateway-ids "$NAT_ID"
echo "NAT gateway $NAT_ID is available"

# 3. Private route table: send internet-bound traffic to the NAT
aws ec2 create-route --route-table-id "$RT_PRIVATE" --destination-cidr-block 0.0.0.0/0 --nat-gateway-id "$NAT_ID" >/dev/null
aws ec2 describe-route-tables --route-table-ids "$RT_PRIVATE" \
  --query 'RouteTables[0].Routes[].[DestinationCidrBlock,GatewayId||NatGatewayId,State]' --output table
# Expected:
#   | 10.0.0.0/16 | local                  | active |
#   | 0.0.0.0/0   | nat-0a1b2c3d4e5f67890  | active |

printf 'NAT_ID=%s\nEIP_ALLOC=%s\nNAT_EIP=%s\n' "$NAT_ID" "$EIP_ALLOC" "$EIP" >> "$STATE_FILE"
echo "Next: ./test-from-b.sh  (B may take ~5 minutes to register with SSM now that it can call out)"
