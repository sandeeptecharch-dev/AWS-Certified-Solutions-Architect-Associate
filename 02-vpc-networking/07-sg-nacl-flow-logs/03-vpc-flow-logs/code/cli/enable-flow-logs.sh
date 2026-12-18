#!/usr/bin/env bash
# Lab 3 (2.7): VPC Flow Logs for the lab VPC -> CloudWatch Logs, custom format, 1-minute windows,
# plus a metric filter + alarm for rejected connections to the DB port (5432).
# Needs the Lab 1 base (../../01-security-groups/code/cli/create-sg-lab.sh) and its .lab27.env.
# 💰 COST: CloudWatch Logs ingestion $0.67/GB in Mumbai. This lab writes a few MB = well under $0.10.
#    The log group keeps data for 1 day only. Logs Insights queries: $0.0067/GB scanned (tiny here).
#    1 CloudWatch alarm: free tier covers 10 alarms, else $0.10/month.
set -euo pipefail
STATE_FILE="$(cd "$(dirname "$0")/../../../01-security-groups/code/cli" && pwd)/.lab27.env"
# shellcheck source=/dev/null
source "$STATE_FILE"
export AWS_REGION
LOG_GROUP=/shopfast/lab27/vpc-flow
ROLE=shopfast-lab27-flowlogs-role
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

# shellcheck disable=SC2016  # ${...} here are flow-log field names, not shell variables
# Same field order as the Terraform code: 14 default fields first, then the useful extras.
FORMAT='${version} ${account-id} ${interface-id} ${srcaddr} ${dstaddr} ${srcport} ${dstport} ${protocol} ${packets} ${bytes} ${start} ${end} ${action} ${log-status} ${vpc-id} ${subnet-id} ${instance-id} ${tcp-flags} ${pkt-srcaddr} ${pkt-dstaddr} ${az-id} ${flow-direction} ${traffic-path} ${pkt-dst-aws-service}'

echo "1/4 Log group $LOG_GROUP (retention 1 day)"
aws logs create-log-group --log-group-name "$LOG_GROUP" --tags Project=shopfast-lab27 2>/dev/null || true
aws logs put-retention-policy --log-group-name "$LOG_GROUP" --retention-in-days 1

echo "2/4 IAM role $ROLE (trusts vpc-flow-logs.amazonaws.com from this account only)"
TRUST=$(cat <<JSON
{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"vpc-flow-logs.amazonaws.com"},
 "Action":"sts:AssumeRole","Condition":{"StringEquals":{"aws:SourceAccount":"$ACCOUNT_ID"},
 "ArnLike":{"aws:SourceArn":"arn:aws:ec2:$AWS_REGION:$ACCOUNT_ID:vpc-flow-log/*"}}}]}
JSON
)
WRITE=$(cat <<JSON
{"Version":"2012-10-17","Statement":[{"Effect":"Allow",
 "Action":["logs:CreateLogStream","logs:PutLogEvents","logs:DescribeLogStreams"],
 "Resource":"arn:aws:logs:$AWS_REGION:$ACCOUNT_ID:log-group:$LOG_GROUP:*"}]}
JSON
)
aws iam create-role --role-name "$ROLE" --assume-role-policy-document "$TRUST" \
  --tags Key=Project,Value=shopfast-lab27 >/dev/null 2>&1 || echo "   (role already exists)"
aws iam put-role-policy --role-name "$ROLE" --policy-name write-to-log-group --policy-document "$WRITE"
sleep 10   # let IAM propagate

echo "3/4 Flow log on $VPC: ALL traffic, 60-second windows, custom format"
FL=$(aws ec2 create-flow-logs --resource-type VPC --resource-ids "$VPC" --traffic-type ALL \
  --log-destination-type cloud-watch-logs --log-group-name "$LOG_GROUP" \
  --deliver-logs-permission-arn "arn:aws:iam::$ACCOUNT_ID:role/$ROLE" \
  --max-aggregation-interval 60 --log-format "$FORMAT" \
  --tag-specifications "ResourceType=vpc-flow-log,Tags=[{Key=Name,Value=shopfast-lab27-flow},{Key=Project,Value=shopfast-lab27}]" \
  --query 'FlowLogIds[0]' --output text)
echo "FLOW_LOG_ID=$FL" >> "$STATE_FILE"

echo "4/4 Metric filter + alarm: >= 3 REJECTs to port 5432 in 5 minutes"
aws logs put-metric-filter --log-group-name "$LOG_GROUP" --filter-name db-port-rejects \
  --filter-pattern '[version, account, eni, srcaddr, dstaddr, srcport, dstport=5432, protocol=6, packets, bytes, start, end, action=REJECT, ...]' \
  --metric-transformations metricName=DbPortRejects,metricNamespace=ShopFast/Lab27,metricValue=1,defaultValue=0
aws cloudwatch put-metric-alarm --alarm-name shopfast-lab27-db-port-rejects \
  --alarm-description "Someone outside the web tier is knocking on the DB port" \
  --namespace ShopFast/Lab27 --metric-name DbPortRejects --statistic Sum --period 300 \
  --evaluation-periods 1 --threshold 3 --comparison-operator GreaterThanOrEqualToThreshold \
  --treat-missing-data notBreaching

aws ec2 describe-flow-logs --flow-log-ids "$FL" --query 'FlowLogs[0].[FlowLogId,DeliverLogsStatus,TrafficType]' --output text
# Expected: fl-0a1b2c3d4e5f67890   SUCCESS   ALL
echo "Next: ./make-noise.sh, wait ~5 minutes, then ./run-insights.sh"
