#!/usr/bin/env bash
# Delete everything tagged Project=shopfast-lab291, in a safe order:
#   1. Reachability Analyzer analyses + paths   2. peering connections
#   3. ENIs, security groups, subnets, route tables, VPCs
# Safe to run more than once.
set -uo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG_PROJECT="shopfast-lab291"
F="Name=tag:Project,Values=$TAG_PROJECT"

# 1. Reachability Analyzer
for p in $(aws ec2 describe-network-insights-paths --filters "$F" --query 'NetworkInsightsPaths[].NetworkInsightsPathId' --output text); do
  for a in $(aws ec2 describe-network-insights-analyses --network-insights-path-id "$p" --query 'NetworkInsightsAnalyses[].NetworkInsightsAnalysisId' --output text); do
    aws ec2 delete-network-insights-analysis --network-insights-analysis-id "$a" >/dev/null; done
  aws ec2 delete-network-insights-path --network-insights-path-id "$p" >/dev/null && echo "Deleted path $p"
done

# 2. Peerings
for pcx in $(aws ec2 describe-vpc-peering-connections --filters "$F" "Name=status-code,Values=active,pending-acceptance" \
    --query 'VpcPeeringConnections[].VpcPeeringConnectionId' --output text); do
  aws ec2 delete-vpc-peering-connection --vpc-peering-connection-id "$pcx" >/dev/null && echo "Deleted $pcx"
done

# 3. Network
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
rm -f "$(dirname "$0")/.lab291.env"
echo "Cleanup finished. Check: aws ec2 describe-vpcs --filters $F --query 'Vpcs[].VpcId'  (expect [])"
