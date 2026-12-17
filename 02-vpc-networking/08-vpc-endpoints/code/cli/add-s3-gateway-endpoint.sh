#!/usr/bin/env bash
# Lab 2, step 5: add a GATEWAY endpoint for S3 to the demo-private route table. FREE.
# It does not create an ENI. It adds a ROUTE: destination = S3 prefix list (pl-...), target = vpce-...
set -euo pipefail
STATE_FILE="$(dirname "$0")/.lab28.env"
# shellcheck source=/dev/null
source "$STATE_FILE"
TAG_PROJECT="shopfast-lab28"

S3_GW=$(aws ec2 create-vpc-endpoint --vpc-id "$VPC_ID" --vpc-endpoint-type Gateway \
  --service-name "com.amazonaws.${AWS_REGION}.s3" --route-table-ids "$RT_PRIVATE" \
  --tag-specifications "ResourceType=vpc-endpoint,Tags=[{Key=Name,Value=demo-s3-gw},{Key=Project,Value=$TAG_PROJECT}]" \
  --query VpcEndpoint.VpcEndpointId --output text)
echo "S3_GW=$S3_GW" >> "$STATE_FILE"
echo "Created S3 gateway endpoint $S3_GW"

sleep 5
echo "Routes in demo-private ($RT_PRIVATE):"
aws ec2 describe-route-tables --route-table-ids "$RT_PRIVATE" \
  --query 'RouteTables[0].Routes[].[DestinationCidrBlock||DestinationPrefixListId, GatewayId, State]' --output table
echo "Next: ./test-from-b.sh  (S3 download should now work; the internet should still time out)"
# Expected (IDs differ):
#   |  10.0.0.0/16  |  local                 |  active |
#   |  pl-78a54011  |  vpce-0a1b2c3d4e5f6789 |  active |
