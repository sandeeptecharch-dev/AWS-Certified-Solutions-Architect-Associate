#!/usr/bin/env bash
# Delete everything tagged Project=shopfast-lab293 (stops ~$0.19/hour). Order:
#   1. alarms   2. VPN connection (wait)   3. customer gateway   4. TGW attachments (wait)
#   5. TGW route tables + TGW   6. VPC resources   7. local config files with PSKs
# Safe to run more than once.
set -uo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab293"
F="Name=tag:Project,Values=$TAG_PROJECT"

ALARMS=$(aws cloudwatch describe-alarms --alarm-name-prefix "$TAG_PROJECT" --query 'MetricAlarms[].AlarmName' --output text)
[[ -n "$ALARMS" ]] && aws cloudwatch delete-alarms --alarm-names $ALARMS && echo "Deleted alarms"

for VPN in $(aws ec2 describe-vpn-connections --filters "$F" "Name=state,Values=pending,available" --query 'VpnConnections[].VpnConnectionId' --output text); do
  aws ec2 delete-vpn-connection --vpn-connection-id "$VPN" && echo "Deleting $VPN"
  for _ in $(seq 1 40); do
    S=$(aws ec2 describe-vpn-connections --vpn-connection-ids "$VPN" --query 'VpnConnections[0].State' --output text)
    [[ "$S" == "deleted" ]] && break; sleep 15
  done
done
for CGW in $(aws ec2 describe-customer-gateways --filters "$F" "Name=state,Values=available" --query 'CustomerGateways[].CustomerGatewayId' --output text); do
  aws ec2 delete-customer-gateway --customer-gateway-id "$CGW" && echo "Deleted $CGW"
done

for TGW in $(aws ec2 describe-transit-gateways --filters "$F" "Name=state,Values=available,pending,modifying" --query 'TransitGateways[].TransitGatewayId' --output text); do
  for a in $(aws ec2 describe-transit-gateway-vpc-attachments --filters "Name=transit-gateway-id,Values=$TGW" "Name=state,Values=available,pending,modifying" \
      --query 'TransitGatewayVpcAttachments[].TransitGatewayAttachmentId' --output text); do
    aws ec2 delete-transit-gateway-vpc-attachment --transit-gateway-attachment-id "$a" >/dev/null && echo "Deleting attachment $a"; done
  for _ in $(seq 1 60); do
    LEFT=$(aws ec2 describe-transit-gateway-attachments --filters "Name=transit-gateway-id,Values=$TGW" "Name=state,Values=available,pending,modifying,deleting" \
      --query 'length(TransitGatewayAttachments)' --output text)
    [[ "$LEFT" == "0" ]] && break; echo "  waiting for $LEFT attachment(s)..."; sleep 15
  done
  for rt in $(aws ec2 describe-transit-gateway-route-tables --filters "Name=transit-gateway-id,Values=$TGW" \
      --query 'TransitGatewayRouteTables[?State==`available`].TransitGatewayRouteTableId' --output text); do
    aws ec2 delete-transit-gateway-route-table --transit-gateway-route-table-id "$rt" >/dev/null && echo "Deleted $rt"; done
  aws ec2 delete-transit-gateway --transit-gateway-id "$TGW" >/dev/null && echo "Deleting TGW $TGW"
  for _ in $(seq 1 60); do
    S=$(aws ec2 describe-transit-gateways --transit-gateway-ids "$TGW" --query 'TransitGateways[0].State' --output text)
    [[ "$S" == "deleted" ]] && break; sleep 10
  done
done

for VPC in $(aws ec2 describe-vpcs --filters "$F" --query 'Vpcs[].VpcId' --output text); do
  for s in $(aws ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC" --query 'Subnets[].SubnetId' --output text); do
    aws ec2 delete-subnet --subnet-id "$s"; done
  for rt in $(aws ec2 describe-route-tables --filters "Name=vpc-id,Values=$VPC" --query 'RouteTables[?Associations[0].Main!=`true`].RouteTableId' --output text); do
    aws ec2 delete-route-table --route-table-id "$rt"; done
  aws ec2 delete-vpc --vpc-id "$VPC" && echo "Deleted $VPC"
done
rm -f "$(dirname "$0")"/vpn-config-*.txt "$(dirname "$0")/.lab293.env"
echo "Cleanup finished (local VPN config files with pre-shared keys removed)."
