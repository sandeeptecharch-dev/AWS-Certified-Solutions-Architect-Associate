#!/usr/bin/env bash
# Lab 3 Part A: the Bhiwandi warehouse VPN on a Transit Gateway.
#   prod VPC 10.0.0.0/16 (one app subnet + one /28 TGW subnet), TGW (defaults off, ECMP on),
#   customer gateway = YOUR public IP (a stand-in for the warehouse router), BGP VPN, TGW route tables,
#   VPC route 172.20.0.0/16 -> TGW, and a CloudWatch alarm per tunnel.
# Both tunnels stay DOWN (no IPsec device answers at your IP). That is expected and safe.
# 💰 COSTS MONEY: VPN $0.05/h + TGW VPN attachment $0.07/h + TGW VPC attachment $0.07/h ≈ $0.19/hour.
# Tagged Project=shopfast-lab293. IDs saved to .lab293.env. Run ./cleanup.sh the same day.
set -euo pipefail

export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab293"
STATE_FILE="$(dirname "$0")/.lab293.env"
tags() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$TAG_PROJECT},{Key=Environment,Value=dev}]"; }
save() { echo "$1=$2" >> "$STATE_FILE"; }
: > "$STATE_FILE"

CGW_IP="${CGW_IP:-$(curl -s https://checkip.amazonaws.com)}"
echo "Customer gateway IP (your public IP, standing in for the warehouse router): $CGW_IP"
AZ_A=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)

# 1. TGW (takes a few minutes)
TGW=$(aws ec2 create-transit-gateway --description "ShopFast lab hub (VPN)" \
  --options AmazonSideAsn=64512,DefaultRouteTableAssociation=disable,DefaultRouteTablePropagation=disable,VpnEcmpSupport=enable,DnsSupport=enable \
  --tag-specifications "$(tags transit-gateway ${TAG_PROJECT}-tgw)" --query 'TransitGateway.TransitGatewayId' --output text)
save TGW "$TGW"

# 2. prod VPC
VPC=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 --tag-specifications "$(tags vpc ${TAG_PROJECT}-prod)" --query 'Vpc.VpcId' --output text)
aws ec2 wait vpc-available --vpc-ids "$VPC"
APP=$(aws ec2 create-subnet --vpc-id "$VPC" --cidr-block 10.0.16.0/20 --availability-zone "$AZ_A" \
  --tag-specifications "$(tags subnet ${TAG_PROJECT}-prod-app-a)" --query 'Subnet.SubnetId' --output text)
TGWSUB=$(aws ec2 create-subnet --vpc-id "$VPC" --cidr-block 10.0.255.0/28 --availability-zone "$AZ_A" \
  --tag-specifications "$(tags subnet ${TAG_PROJECT}-prod-tgw-a)" --query 'Subnet.SubnetId' --output text)
RT=$(aws ec2 create-route-table --vpc-id "$VPC" --tag-specifications "$(tags route-table ${TAG_PROJECT}-prod-app)" \
  --query 'RouteTable.RouteTableId' --output text)
aws ec2 associate-route-table --route-table-id "$RT" --subnet-id "$APP" >/dev/null
save VPC "$VPC"; save RT "$RT"
echo "prod VPC $VPC ready"

# 3. Customer gateway + VPN (BGP). Hardened tunnel options for both tunnels.
CGW=$(aws ec2 create-customer-gateway --type ipsec.1 --bgp-asn 65020 --ip-address "$CGW_IP" \
  --tag-specifications "$(tags customer-gateway ${TAG_PROJECT}-bhiwandi-router-1)" \
  --query 'CustomerGateway.CustomerGatewayId' --output text)
save CGW "$CGW"

echo "Waiting for the TGW to become available (2-5 minutes)..."
for _ in $(seq 1 60); do
  S=$(aws ec2 describe-transit-gateways --transit-gateway-ids "$TGW" --query 'TransitGateways[0].State' --output text)
  [[ "$S" == "available" ]] && break; sleep 10
done

TUNNEL='{"IKEVersions":[{"Value":"ikev2"}],"Phase1EncryptionAlgorithms":[{"Value":"AES256"}],"Phase1IntegrityAlgorithms":[{"Value":"SHA2-256"}],"Phase1DHGroupNumbers":[{"Value":14}],"Phase2EncryptionAlgorithms":[{"Value":"AES256"}],"Phase2IntegrityAlgorithms":[{"Value":"SHA2-256"}],"Phase2DHGroupNumbers":[{"Value":14}],"DPDTimeoutAction":"restart","StartupAction":"start"}'
VPN=$(aws ec2 create-vpn-connection --type ipsec.1 --customer-gateway-id "$CGW" --transit-gateway-id "$TGW" \
  --options "{\"StaticRoutesOnly\":false,\"TunnelOptions\":[$TUNNEL,$TUNNEL]}" \
  --tag-specifications "$(tags vpn-connection ${TAG_PROJECT}-bhiwandi-vpn-1)" \
  --query 'VpnConnection.VpnConnectionId' --output text)
save VPN "$VPN"; echo "VPN $VPN created (pending ~5 minutes)"

# 4. VPC attachment
ATT_VPC=$(aws ec2 create-transit-gateway-vpc-attachment --transit-gateway-id "$TGW" --vpc-id "$VPC" --subnet-ids "$TGWSUB" \
  --tag-specifications "$(tags transit-gateway-attachment ${TAG_PROJECT}-att-prod)" \
  --query 'TransitGatewayVpcAttachment.TransitGatewayAttachmentId' --output text)
save ATT_VPC "$ATT_VPC"

echo "Waiting for the VPN and attachments to become available..."
for _ in $(seq 1 60); do
  VS=$(aws ec2 describe-vpn-connections --vpn-connection-ids "$VPN" --query 'VpnConnections[0].State' --output text)
  AS=$(aws ec2 describe-transit-gateway-vpc-attachments --transit-gateway-attachment-ids "$ATT_VPC" --query 'TransitGatewayVpcAttachments[0].State' --output text)
  [[ "$VS" == "available" && "$AS" == "available" ]] && break; sleep 15
done
ATT_VPN=$(aws ec2 describe-transit-gateway-attachments --filters "Name=resource-id,Values=$VPN" \
  --query 'TransitGatewayAttachments[0].TransitGatewayAttachmentId' --output text)
save ATT_VPN "$ATT_VPN"

# 5. TGW route tables: rt-prod (prod + learns warehouse), rt-onprem (VPN + learns prod)
mkrt() { aws ec2 create-transit-gateway-route-table --transit-gateway-id "$TGW" \
  --tag-specifications "$(tags transit-gateway-route-table ${TAG_PROJECT}-rt-$1)" \
  --query 'TransitGatewayRouteTable.TransitGatewayRouteTableId' --output text; }
RT_PROD=$(mkrt prod); RT_ONPREM=$(mkrt onprem); save RT_PROD "$RT_PROD"; save RT_ONPREM "$RT_ONPREM"
sleep 30
aws ec2 associate-transit-gateway-route-table --transit-gateway-route-table-id "$RT_PROD" --transit-gateway-attachment-id "$ATT_VPC" >/dev/null
aws ec2 associate-transit-gateway-route-table --transit-gateway-route-table-id "$RT_ONPREM" --transit-gateway-attachment-id "$ATT_VPN" >/dev/null
aws ec2 enable-transit-gateway-route-table-propagation --transit-gateway-route-table-id "$RT_PROD" --transit-gateway-attachment-id "$ATT_VPN" >/dev/null
aws ec2 enable-transit-gateway-route-table-propagation --transit-gateway-route-table-id "$RT_ONPREM" --transit-gateway-attachment-id "$ATT_VPC" >/dev/null
aws ec2 create-route --route-table-id "$RT" --destination-cidr-block 172.20.0.0/16 --transit-gateway-id "$TGW" >/dev/null

# 6. One alarm per tunnel
for ip in $(aws ec2 describe-vpn-connections --vpn-connection-ids "$VPN" --query 'VpnConnections[0].VgwTelemetry[].OutsideIpAddress' --output text); do
  aws cloudwatch put-metric-alarm --alarm-name "${TAG_PROJECT}-tunnel-$ip-down" \
    --alarm-description "Warehouse VPN tunnel $ip is DOWN" --namespace AWS/VPN --metric-name TunnelState \
    --dimensions Name=VpnId,Value="$VPN" Name=TunnelIpAddress,Value="$ip" --statistic Minimum --period 300 \
    --evaluation-periods 1 --threshold 1 --comparison-operator LessThanThreshold --treat-missing-data breaching \
    --tags Key=Project,Value="$TAG_PROJECT"
  echo "Alarm created for tunnel $ip"
done

echo
echo "Done. State in $STATE_FILE.  💰 ~\$0.19/hour until ./cleanup.sh"
echo "Next: python3 vpn_status.py --vpn $VPN   and   ./download-config.sh"
