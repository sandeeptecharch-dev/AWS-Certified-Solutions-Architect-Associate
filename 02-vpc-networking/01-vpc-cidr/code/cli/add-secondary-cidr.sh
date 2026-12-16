#!/usr/bin/env bash
# "Our VPC is full": add a secondary CIDR to an existing VPC and create a subnet in it.
# Free (VPC CIDRs and subnets cost nothing). Tagged Project=shopfast-lab-cidr for cleanup.
# Usage: ./add-secondary-cidr.sh <vpc-id> [secondary-cidr] [az]
#        ./add-secondary-cidr.sh --cleanup <vpc-id>
set -euo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"

if [[ "${1:-}" == "--cleanup" ]]; then
  VPC_ID="${2:?vpc-id}"
  for S in $(aws ec2 describe-subnets --filters Name=vpc-id,Values="$VPC_ID" Name=tag:Project,Values=shopfast-lab-cidr \
      --query 'Subnets[].SubnetId' --output text); do
    aws ec2 delete-subnet --subnet-id "$S"; echo "deleted $S"
  done
  for A in $(aws ec2 describe-vpcs --vpc-ids "$VPC_ID" \
      --query 'Vpcs[0].CidrBlockAssociationSet[1:].AssociationId' --output text); do
    aws ec2 disassociate-vpc-cidr-block --association-id "$A" >/dev/null; echo "removed secondary CIDR $A"
  done
  exit 0
fi

VPC_ID="${1:?usage: $0 <vpc-id> [secondary-cidr] [az]}"
CIDR="${2:-100.64.0.0/16}"   # shared address space: popular for EKS pods, rarely clashes
AZ="${3:-${AWS_REGION}a}"

# 1. Associate the secondary CIDR (max 5 IPv4 CIDRs per VPC by default)
ASSOC=$(aws ec2 associate-vpc-cidr-block --vpc-id "$VPC_ID" --cidr-block "$CIDR" \
  --query 'CidrBlockAssociation.AssociationId' --output text)
echo "Associating $CIDR ($ASSOC)..."
for _ in $(seq 1 20); do
  STATE=$(aws ec2 describe-vpcs --vpc-ids "$VPC_ID" \
    --query "Vpcs[0].CidrBlockAssociationSet[?AssociationId=='$ASSOC'].CidrBlockState.State | [0]" --output text)
  [[ "$STATE" == "associated" ]] && break
  sleep 3
done
echo "State: $STATE"            # Expected: associated

# 2. Create a /20 pod subnet inside the new range
SUBNET_CIDR=$(python3 -c "import ipaddress,sys; print(next(ipaddress.ip_network(sys.argv[1]).subnets(new_prefix=20)))" "$CIDR")
SUBNET=$(aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block "$SUBNET_CIDR" --availability-zone "$AZ" \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=shopfast-pods-$AZ},{Key=Project,Value=shopfast-lab-cidr}]" \
  --query 'Subnet.[SubnetId,CidrBlock,AvailableIpAddressCount]' --output text)
echo "Subnet: $SUBNET"          # Expected: subnet-0...  100.64.0.0/20  4091

echo "Note: the new range gets a 'local' route automatically in every route table of this VPC."
echo "Cleanup: $0 --cleanup $VPC_ID"
