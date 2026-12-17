#!/usr/bin/env bash
# Lab 2, step 3: add 3 INTERFACE endpoints (PrivateLink) so private instance B can reach Systems Manager.
#   com.amazonaws.<region>.ssm          - the SSM API (register, get commands)
#   com.amazonaws.<region>.ssmmessages  - Session Manager / Run Command data channel
#   com.amazonaws.<region>.ec2messages  - older agent message channel (safe to include)
# Each one = one ENI with a private IP in demo-private, private DNS ON, SG = 443 from the VPC.
# 💰 COSTS MONEY: ~$0.013/hour per endpoint per AZ (3 x 1 AZ ≈ $0.04/hour) + ~$0.01/GB, ap-south-1.
#    Billing starts now and runs until cleanup.sh deletes them.
set -euo pipefail
STATE_FILE="$(dirname "$0")/.lab28.env"
# shellcheck source=/dev/null
source "$STATE_FILE"
TAG_PROJECT="shopfast-lab28"

IDS=()
for svc in ssm ssmmessages ec2messages; do
  ID=$(aws ec2 create-vpc-endpoint --vpc-id "$VPC_ID" --vpc-endpoint-type Interface \
    --service-name "com.amazonaws.${AWS_REGION}.${svc}" \
    --subnet-ids "$PRIV_SUBNET" --security-group-ids "$VPCE_SG" --private-dns-enabled \
    --tag-specifications "ResourceType=vpc-endpoint,Tags=[{Key=Name,Value=demo-${svc}},{Key=Project,Value=$TAG_PROJECT}]" \
    --query VpcEndpoint.VpcEndpointId --output text)
  echo "Created interface endpoint $svc -> $ID"
  IDS+=("$ID")
done

# There is no CLI waiter for endpoints, so poll until all are "available" (usually 1-3 minutes).
echo "Waiting for endpoints to become available..."
for _ in $(seq 1 40); do
  PENDING=$(aws ec2 describe-vpc-endpoints --vpc-endpoint-ids "${IDS[@]}" \
    --query 'VpcEndpoints[?State!=`available`].VpcEndpointId' --output text)
  [[ -z "$PENDING" ]] && break
  sleep 10
done

echo "SSM_ENDPOINTS=\"${IDS[*]}\"" >> "$STATE_FILE"
aws ec2 describe-network-interfaces --filters Name=vpc-id,Values="$VPC_ID" Name=interface-type,Values=vpc_endpoint \
  --query 'NetworkInterfaces[].[PrivateIpAddress,Description]' --output table
echo "Next: ./test-from-b.sh  (B should come Online in SSM within a few minutes)"
# Expected (IPs differ):
#   |  10.0.16.40 |  VPC Endpoint Interface vpce-0aa...  |
#   |  10.0.16.41 |  VPC Endpoint Interface vpce-0bb...  |
#   |  10.0.16.42 |  VPC Endpoint Interface vpce-0cc...  |
