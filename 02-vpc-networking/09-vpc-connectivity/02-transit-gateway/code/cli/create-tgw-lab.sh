#!/usr/bin/env bash
# Lab 2: Transit Gateway hub with segmentation.
#   VPCs: prod 10.0.0.0/16, dev 10.2.0.0/16, shared 10.100.0.0/16 (one AZ each to keep it short)
#   TGW shopfast-lab292-tgw with default association/propagation OFF
#   Route tables: rt-prod (learns prod+shared), rt-nonprod (learns dev+shared, prod = blackhole),
#                 rt-shared (learns all)
# 💰 COSTS MONEY: 3 VPC attachments x $0.07/hour = ~$0.21/hour in ap-south-1, from creation until cleanup.sh.
# Everything is tagged Project=shopfast-lab292. IDs are saved to .lab292.env.
set -euo pipefail

export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab292"
STATE_FILE="$(dirname "$0")/.lab292.env"
tags() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$TAG_PROJECT},{Key=Environment,Value=dev}]"; }
AZ_A=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)
: > "$STATE_FILE"
save() { echo "$1=$2" >> "$STATE_FILE"; }

# ---- 1. TGW first (it takes a few minutes to become available) ---------------------------
TGW=$(aws ec2 create-transit-gateway --description "ShopFast lab hub" \
  --options AmazonSideAsn=64512,DefaultRouteTableAssociation=disable,DefaultRouteTablePropagation=disable,DnsSupport=enable,VpnEcmpSupport=enable \
  --tag-specifications "$(tags transit-gateway ${TAG_PROJECT}-tgw)" --query 'TransitGateway.TransitGatewayId' --output text)
save TGW "$TGW"; echo "TGW $TGW created (pending)..."

# ---- 2. VPCs: app subnet /20 + TGW subnet /28, one route table, a test ENI ----------------
make_vpc() {  # make_vpc <name> <cidr> <app /20> <tgw /28>
  local name=$1 vpc app tgws rt sg eni
  vpc=$(aws ec2 create-vpc --cidr-block "$2" --tag-specifications "$(tags vpc ${TAG_PROJECT}-$name)" --query 'Vpc.VpcId' --output text)
  aws ec2 wait vpc-available --vpc-ids "$vpc"
  app=$(aws ec2 create-subnet --vpc-id "$vpc" --cidr-block "$3" --availability-zone "$AZ_A" \
    --tag-specifications "$(tags subnet ${TAG_PROJECT}-$name-app-a)" --query 'Subnet.SubnetId' --output text)
  tgws=$(aws ec2 create-subnet --vpc-id "$vpc" --cidr-block "$4" --availability-zone "$AZ_A" \
    --tag-specifications "$(tags subnet ${TAG_PROJECT}-$name-tgw-a)" --query 'Subnet.SubnetId' --output text)
  rt=$(aws ec2 create-route-table --vpc-id "$vpc" --tag-specifications "$(tags route-table ${TAG_PROJECT}-$name-app)" \
    --query 'RouteTable.RouteTableId' --output text)
  aws ec2 associate-route-table --route-table-id "$rt" --subnet-id "$app" >/dev/null
  sg=$(aws ec2 create-security-group --vpc-id "$vpc" --group-name "${TAG_PROJECT}-$name-test" \
    --description "Lab 2.9.2 test ENI: HTTPS from 10.0.0.0/8" \
    --tag-specifications "$(tags security-group ${TAG_PROJECT}-$name-test)" --query GroupId --output text)
  aws ec2 authorize-security-group-ingress --group-id "$sg" \
    --ip-permissions 'IpProtocol=tcp,FromPort=443,ToPort=443,IpRanges=[{CidrIp=10.0.0.0/8}]' >/dev/null
  eni=$(aws ec2 create-network-interface --subnet-id "$app" --groups "$sg" --description "test target ($name)" \
    --tag-specifications "$(tags network-interface ${TAG_PROJECT}-$name-test-eni)" \
    --query 'NetworkInterface.NetworkInterfaceId' --output text)
  save "VPC_$name" "$vpc"; save "TGWSUB_$name" "$tgws"; save "RT_$name" "$rt"; save "ENI_$name" "$eni"
  echo "  $name: $vpc  app $app  tgw-subnet $tgws  eni $eni"
}
make_vpc prod   10.0.0.0/16   10.0.16.0/20   10.0.255.0/28
make_vpc dev    10.2.0.0/16   10.2.16.0/20   10.2.255.0/28
make_vpc shared 10.100.0.0/16 10.100.16.0/20 10.100.255.0/28
# shellcheck disable=SC1090
source "$STATE_FILE"

echo "Waiting for the TGW to become available (2-5 minutes)..."
for _ in $(seq 1 60); do
  S=$(aws ec2 describe-transit-gateways --transit-gateway-ids "$TGW" --query 'TransitGateways[0].State' --output text)
  [[ "$S" == "available" ]] && break; sleep 10
done
echo "  TGW state: $S"

# ---- 3. Attachments (💰 billing starts here) ------------------------------------------------
attach() {  # attach <name>
  local vpc_var="VPC_$1" sub_var="TGWSUB_$1" att
  att=$(aws ec2 create-transit-gateway-vpc-attachment --transit-gateway-id "$TGW" --vpc-id "${!vpc_var}" \
    --subnet-ids "${!sub_var}" --tag-specifications "$(tags transit-gateway-attachment ${TAG_PROJECT}-att-$1)" \
    --query 'TransitGatewayVpcAttachment.TransitGatewayAttachmentId' --output text)
  save "ATT_$1" "$att"; echo "  attachment $1: $att"
}
attach prod; attach dev; attach shared
# shellcheck disable=SC1090
source "$STATE_FILE"
echo "Waiting for attachments to become available..."
for _ in $(seq 1 60); do
  P=$(aws ec2 describe-transit-gateway-vpc-attachments --transit-gateway-attachment-ids "$ATT_prod" "$ATT_dev" "$ATT_shared" \
    --query 'length(TransitGatewayVpcAttachments[?State!=`available`])' --output text)
  [[ "$P" == "0" ]] && break; sleep 10
done

# ---- 4. TGW route tables: associate + propagate ------------------------------------------
mkrt() {
  local rt
  rt=$(aws ec2 create-transit-gateway-route-table --transit-gateway-id "$TGW" \
    --tag-specifications "$(tags transit-gateway-route-table ${TAG_PROJECT}-rt-$1)" \
    --query 'TransitGatewayRouteTable.TransitGatewayRouteTableId' --output text)
  save "TGWRT_$1" "$rt"; echo "  route table $1: $rt"
}
mkrt prod; mkrt nonprod; mkrt shared
# shellcheck disable=SC1090
source "$STATE_FILE"
for _ in $(seq 1 30); do
  P=$(aws ec2 describe-transit-gateway-route-tables --transit-gateway-route-table-ids "$TGWRT_prod" "$TGWRT_nonprod" "$TGWRT_shared" \
    --query 'length(TransitGatewayRouteTables[?State!=`available`])' --output text)
  [[ "$P" == "0" ]] && break; sleep 5
done

assoc() { aws ec2 associate-transit-gateway-route-table --transit-gateway-route-table-id "$1" --transit-gateway-attachment-id "$2" >/dev/null; }
prop()  { aws ec2 enable-transit-gateway-route-table-propagation --transit-gateway-route-table-id "$1" --transit-gateway-attachment-id "$2" >/dev/null; }

assoc "$TGWRT_prod" "$ATT_prod"; assoc "$TGWRT_nonprod" "$ATT_dev"; assoc "$TGWRT_shared" "$ATT_shared"
prop "$TGWRT_prod" "$ATT_prod";     prop "$TGWRT_prod" "$ATT_shared"
prop "$TGWRT_nonprod" "$ATT_dev";   prop "$TGWRT_nonprod" "$ATT_shared"
prop "$TGWRT_shared" "$ATT_prod";   prop "$TGWRT_shared" "$ATT_dev";  prop "$TGWRT_shared" "$ATT_shared"
aws ec2 create-transit-gateway-route --transit-gateway-route-table-id "$TGWRT_nonprod" \
  --destination-cidr-block 10.0.0.0/16 --blackhole >/dev/null
echo "  associations, propagations and the nonprod -> prod blackhole are in place"

# ---- 5. VPC routes: 10.0.0.0/8 -> TGW --------------------------------------------------------
for n in prod dev shared; do
  rt_var="RT_$n"
  aws ec2 create-route --route-table-id "${!rt_var}" --destination-cidr-block 10.0.0.0/8 --transit-gateway-id "$TGW" >/dev/null
done
echo
echo "Done. State in $STATE_FILE.  💰 ~\$0.21/hour until you run ./cleanup.sh"
echo "Next: ./show-routes.sh  then  ./reachability-test.sh"
