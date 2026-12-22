#!/usr/bin/env bash
# Lab 1 (11.3): a tiny "shop" behind an ALB, with AWS WAF in front of it.
#   - VPC 10.113.0.0/16 with 2 public subnets, internet gateway, security group (port 80 from YOUR IP only)
#   - internet-facing ALB that answers with fixed responses (no EC2, no targets)
#   - web ACL shopfast-lab113 in COUNT mode + logs in CloudWatch Logs
# 💰 COST in ap-south-1 (nothing here is free): ALB $0.0239/h + 2 public IPv4 $0.01/h + WAF about $0.014/h
#    (until 31 Jan 2027: $5/month web ACL + $1/month per rule, prorated hourly;
#     from 1 Feb 2027: $0.01/h per protected resource) + $0.60 per million requests.
#    Two hours = about $0.10. Forgotten for a month = about $35. RUN cleanup.sh WHEN DONE.
# Prereqs: AWS CLI v2 signed in (aws configure sso), python3, curl. Permissions: EC2, ELB, WAFv2, Logs.
set -euo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab113.env"
TAG="shopfast-lab113"
[ -f "$STATE_FILE" ] && { echo "$STATE_FILE already exists. Run cleanup.sh first."; exit 1; }

# save NAME VALUE: remember every resource at once, so cleanup works even if this script stops half-way
save() { echo "$1=$2" >> "$STATE_FILE"; }
ec2_tags() { echo "ResourceType=$1,Tags=[{Key=Project,Value=$TAG},{Key=Name,Value=$TAG}]"; }

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
MY_IP=$(curl -4 -fsS https://checkip.amazonaws.com)
[[ "$MY_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Could not read your public IPv4"; exit 1; }
save AWS_REGION "$AWS_REGION"
save ACCOUNT_ID "$ACCOUNT_ID"

echo "1/6 VPC with two public subnets (an ALB needs two Availability Zones)"
VPC=$(aws ec2 create-vpc --cidr-block 10.113.0.0/16 --tag-specifications "$(ec2_tags vpc)" --query Vpc.VpcId --output text)
save VPC "$VPC"
IGW=$(aws ec2 create-internet-gateway --tag-specifications "$(ec2_tags internet-gateway)" --query InternetGateway.InternetGatewayId --output text)
save IGW "$IGW"
aws ec2 attach-internet-gateway --vpc-id "$VPC" --internet-gateway-id "$IGW"
RT=$(aws ec2 describe-route-tables --filters "Name=vpc-id,Values=$VPC" --query 'RouteTables[0].RouteTableId' --output text)
aws ec2 create-route --route-table-id "$RT" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW" >/dev/null
SUBNET_A=$(aws ec2 create-subnet --vpc-id "$VPC" --cidr-block 10.113.0.0/24 --availability-zone "${AWS_REGION}a" \
  --tag-specifications "$(ec2_tags subnet)" --query Subnet.SubnetId --output text)
save SUBNET_A "$SUBNET_A"
SUBNET_B=$(aws ec2 create-subnet --vpc-id "$VPC" --cidr-block 10.113.1.0/24 --availability-zone "${AWS_REGION}b" \
  --tag-specifications "$(ec2_tags subnet)" --query Subnet.SubnetId --output text)
save SUBNET_B "$SUBNET_B"

echo "2/6 Security group: port 80 from $MY_IP only (nobody else can reach the lab)"
SG=$(aws ec2 create-security-group --vpc-id "$VPC" --group-name "$TAG-alb" --description "Lab 11.3 ALB" \
  --tag-specifications "$(ec2_tags security-group)" --query GroupId --output text)
save SG "$SG"
aws ec2 authorize-security-group-ingress --group-id "$SG" --protocol tcp --port 80 --cidr "$MY_IP/32" >/dev/null

echo "3/6 ALB with fixed responses (2-4 minutes)"
ALB_ARN=$(aws elbv2 create-load-balancer --name "$TAG" --type application --scheme internet-facing \
  --subnets "$SUBNET_A" "$SUBNET_B" --security-groups "$SG" --tags "Key=Project,Value=$TAG" \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text)
save ALB_ARN "$ALB_ARN"
aws elbv2 wait load-balancer-available --load-balancer-arns "$ALB_ARN"
ALB_DNS=$(aws elbv2 describe-load-balancers --load-balancer-arns "$ALB_ARN" --query 'LoadBalancers[0].DNSName' --output text)
save ALB_DNS "$ALB_DNS"
LISTENER=$(aws elbv2 create-listener --load-balancer-arn "$ALB_ARN" --protocol HTTP --port 80 --tags "Key=Project,Value=$TAG" \
  --default-actions 'Type=fixed-response,FixedResponseConfig={StatusCode=200,ContentType=text/plain,MessageBody="ShopFast lab: hello from the origin"}' \
  --query 'Listeners[0].ListenerArn' --output text)
save LISTENER "$LISTENER"

echo "4/6 Web ACL in COUNT mode (watches, blocks nothing)"
"$CLI_DIR/waf-mode.sh" count
# shellcheck disable=SC1090
source "$STATE_FILE"

echo "5/6 Associate the web ACL with the ALB"
for i in $(seq 1 12); do
  if aws wafv2 associate-web-acl --web-acl-arn "$ACL_ARN" --resource-arn "$ALB_ARN" 2>/dev/null; then break; fi
  [ "$i" = 12 ] && { echo "Association kept failing. Run it by hand to see the error."; exit 1; }
  echo "    not ready yet, retrying ($i)"; sleep 10
done

echo "6/6 Logs to CloudWatch Logs (the name MUST start with aws-waf-logs-)"
LOG_GROUP="aws-waf-logs-$TAG"
aws logs create-log-group --log-group-name "$LOG_GROUP" --tags "Project=$TAG"
save LOG_GROUP "$LOG_GROUP"
aws logs put-retention-policy --log-group-name "$LOG_GROUP" --retention-in-days 1
aws wafv2 put-logging-configuration --logging-configuration \
  "ResourceArn=$ACL_ARN,LogDestinationConfigs=arn:aws:logs:$AWS_REGION:$ACCOUNT_ID:log-group:$LOG_GROUP" >/dev/null

echo
echo "Ready: http://$ALB_DNS/"
echo "Next:  ./attack-sim.sh        (COUNT mode: every request should answer 200)"
echo "Then:  ./waf-mode.sh block && sleep 60 && ./attack-sim.sh"
echo "💰 This costs about \$0.05 per hour until you run ./cleanup.sh"
