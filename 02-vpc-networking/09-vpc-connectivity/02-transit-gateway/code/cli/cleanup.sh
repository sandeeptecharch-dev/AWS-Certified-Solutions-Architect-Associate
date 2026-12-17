#!/usr/bin/env bash
# Delete everything tagged Project=shopfast-lab292 (stops the $0.21/hour). Order matters:
#   1. Reachability paths   2. TGW attachments (wait)   3. TGW route tables   4. TGW (wait)
#   5. ENIs, SGs, subnets, route tables, VPCs
# Safe to run more than once.
set -uo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab292"
F="Name=tag:Project,Values=$TAG_PROJECT"

for p in $(aws ec2 describe-network-insights-paths --filters "$F" --query 'NetworkInsightsPaths[].NetworkInsightsPathId' --output text); do
  for a in $(aws ec2 describe-network-insights-analyses --network-insights-path-id "$p" --query 'NetworkInsightsAnalyses[].NetworkInsightsAnalysisId' --output text); do
    aws ec2 delete-network-insights-analysis --network-insights-analysis-id "$a" >/dev/null; done
  aws ec2 delete-network-insights-path --network-insights-path-id "$p" >/dev/null && echo "Deleted path $p"
done

for TGW in $(aws ec2 describe-transit-gateways --filters "$F" "Name=state,Values=available,pending,modifying" --query 'TransitGateways[].TransitGatewayId' --output text); do
  ATTS=$(aws ec2 describe-transit-gateway-vpc-attachments --filters "Name=transit-gateway-id,Values=$TGW" "Name=state,Values=available,pending,modifying" \
    --query 'TransitGatewayVpcAttachments[].TransitGatewayAttachmentId' --output text)
  for a in $ATTS; do aws ec2 delete-transit-gateway-vpc-attachment --transit-gateway-attachment-id "$a" >/dev/null && echo "Deleting attachment $a"; done
  for _ in $(seq 1 60); do
    LEFT=$(aws ec2 describe-transit-gateway-attachments --filters "Name=transit-gateway-id,Values=$TGW" "Name=state,Values=available,pending,modifying,deleting" \
      --query 'length(TransitGatewayAttachments)' --output text)
    [[ "$LEFT" == "0" ]] && break; echo "  waiting for $LEFT attachment(s)..."; sleep 15
  done
  for rt in $(aws ec2 describe-transit-gateway-route-tables --filters "Name=transit-gateway-id,Values=$TGW" "Name=default-association-route-table,Values=false" \
      --query 'TransitGatewayRouteTables[?State==`available`].TransitGatewayRouteTableId' --output text); do
    aws ec2 delete-transit-gateway-route-table --transit-gateway-route-table-id "$rt" >/dev/null && echo "Deleted TGW route table $rt"
  done
  aws ec2 delete-transit-gateway --transit-gateway-id "$TGW" >/dev/null && echo "Deleting TGW $TGW"
  for _ in $(seq 1 60); do
    S=$(aws ec2 describe-transit-gateways --transit-gateway-ids "$TGW" --query 'TransitGateways[0].State' --output text)
    [[ "$S" == "deleted" ]] && break; sleep 10
  done
done

for VPC in $(aws ec2 describe-vpcs --filters "$F" --query 'Vpcs[].VpcId' --output text); do
  for eni in $(aws ec2 describe-network-interfaces --filters "Name=vpc-id,Values=$VPC" --query 'NetworkInterfaces[?Status==`available`].NetworkInterfaceId' --output text); do
    aws ec2 delete-network-interface --network-interface-id "$eni"; done
  for sg in $(aws ec2 describe-security-groups --filters "Name=vpc-id,Values=$VPC" --query 'SecurityGroups[?GroupName!=`default`].GroupId' --output text); do
    aws ec2 delete-security-group --group-id "$sg"; done
  for s in $(aws ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC" --query 'Subnets[].SubnetId' --output text); do
    aws ec2 delete-subnet --subnet-id "$s"; done
  for rt in $(aws ec2 describe-route-tables --filters "Name=vpc-id,Values=$VPC" --query 'RouteTables[?Associations[0].Main!=`true`].RouteTableId' --output text); do
    aws ec2 delete-route-table --route-table-id "$rt"; done
  aws ec2 delete-vpc --vpc-id "$VPC" && echo "Deleted $VPC"
done
rm -f "$(dirname "$0")/.lab292.env"
echo "Cleanup finished. Check: aws ec2 describe-transit-gateways --filters $F --query 'TransitGateways[].State'  (expect [] or deleted)"
