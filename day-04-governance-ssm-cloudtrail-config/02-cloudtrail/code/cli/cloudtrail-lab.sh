#!/usr/bin/env bash
# Lab 2 (11.2): build an audit trail, do something "suspicious", then find out who did it.
#   - S3 bucket shopfast-lab112-trail-<account>-<region> (versioned, SSE-S3, TLS-only, CloudTrail-only writes)
#   - multi-Region trail shopfast-lab112-trail with log file validation
#   - opens port 22 to 0.0.0.0/0 on the Lab 1 security group (Lab 3 catches and fixes it)
#   - finds the event in Event history and explains it with who_did_it.py
# 💰 COST: the FIRST copy of management events per Region is free. If your account already has a
#    trail (Control Tower, org trail, old console trail), this one is a SECOND copy: $2.00 per 100,000
#    events (a quiet lab account logs a few thousand a day = cents). S3 storage: cents.
# Prereqs: Lab 1 done (.lab112.env exists). Permission for CloudTrail, S3, EC2.
set -euo pipefail

CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/../../../01-systems-manager/code/cli/.lab112.env"
[ -f "$STATE_FILE" ] || { echo "Run Lab 1 first (01-systems-manager/code/cli/ssm-lab.sh)."; exit 1; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION
TRAIL="shopfast-lab112-trail"
BUCKET="shopfast-lab112-trail-${ACCOUNT_ID}-${AWS_REGION}"
TRAIL_ARN="arn:aws:cloudtrail:${AWS_REGION}:${ACCOUNT_ID}:trail/${TRAIL}"

echo "0/6 Existing trails in this account (a second copy of management events is paid)"
EXISTING=$(aws cloudtrail describe-trails --include-shadow-trails --query 'length(trailList)' --output text)
aws cloudtrail describe-trails --include-shadow-trails \
  --query 'trailList[].{Name:Name,HomeRegion:HomeRegion,MultiRegion:IsMultiRegionTrail,Org:IsOrganizationTrail}' --output table
if [ "$EXISTING" != "0" ] && [ "${I_ACCEPT_SECOND_COPY:-no}" != "yes" ]; then
  echo "You already have $EXISTING trail(s). Re-run with I_ACCEPT_SECOND_COPY=yes to continue (💰 \$2 per 100k events),"
  echo "or skip Parts A-B and use your existing trail for Part C."
  exit 1
fi

echo "1/6 Log bucket $BUCKET"
aws s3api create-bucket --bucket "$BUCKET" --create-bucket-configuration "LocationConstraint=$AWS_REGION" >/dev/null
aws s3api put-public-access-block --bucket "$BUCKET" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
aws s3api put-bucket-tagging --bucket "$BUCKET" --tagging "TagSet=[{Key=Project,Value=shopfast-lab112}]"
echo "CT_BUCKET=$BUCKET" >> "$STATE_FILE"

echo "2/6 Bucket policy: only THIS trail may write (aws:SourceArn), HTTPS only"
cat > "$CLI_DIR/.trail-bucket-policy.json" <<POLICY
{
  "Version": "2012-10-17",
  "Statement": [
    {"Sid": "AWSCloudTrailAclCheck", "Effect": "Allow", "Principal": {"Service": "cloudtrail.amazonaws.com"},
     "Action": "s3:GetBucketAcl", "Resource": "arn:aws:s3:::$BUCKET",
     "Condition": {"StringEquals": {"aws:SourceArn": "$TRAIL_ARN"}}},
    {"Sid": "AWSCloudTrailWrite", "Effect": "Allow", "Principal": {"Service": "cloudtrail.amazonaws.com"},
     "Action": "s3:PutObject", "Resource": "arn:aws:s3:::$BUCKET/AWSLogs/$ACCOUNT_ID/*",
     "Condition": {"StringEquals": {"s3:x-amz-acl": "bucket-owner-full-control", "aws:SourceArn": "$TRAIL_ARN"}}},
    {"Sid": "DenyInsecureTransport", "Effect": "Deny", "Principal": "*", "Action": "s3:*",
     "Resource": ["arn:aws:s3:::$BUCKET", "arn:aws:s3:::$BUCKET/*"],
     "Condition": {"Bool": {"aws:SecureTransport": "false"}}}
  ]
}
POLICY
aws s3api put-bucket-policy --bucket "$BUCKET" --policy "file://$CLI_DIR/.trail-bucket-policy.json"

echo "3/6 Multi-Region trail with log file validation"
aws cloudtrail create-trail --name "$TRAIL" --s3-bucket-name "$BUCKET" \
  --is-multi-region-trail --include-global-service-events --enable-log-file-validation \
  --tags-list Key=Project,Value=shopfast-lab112 --query TrailARN --output text
aws cloudtrail start-logging --name "$TRAIL"
echo "CT_TRAIL=$TRAIL" >> "$STATE_FILE"
aws cloudtrail get-trail-status --name "$TRAIL" --query '{IsLogging:IsLogging,StartedAt:StartLoggingTime}' --output table

echo "4/6 The 'suspicious' change: port 22 open to the whole internet on $SG"
aws ec2 authorize-security-group-ingress --group-id "$SG" --ip-permissions \
  'IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges=[{CidrIp=0.0.0.0/0,Description="debug temp - lab112"}]' \
  --query 'SecurityGroupRules[0].SecurityGroupRuleId' --output text
echo "    (Lab 3 will catch this with AWS Config and close it automatically. Do not leave it overnight.)"

echo "5/6 Event history (free, 90 days, management events). Events show up in ~5 minutes, sometimes up to 15."
for i in $(seq 1 18); do
  aws cloudtrail lookup-events --lookup-attributes AttributeKey=EventName,AttributeValue=AuthorizeSecurityGroupIngress \
    --max-results 5 > "$CLI_DIR/events.json"
  N=$(python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))["Events"]))' "$CLI_DIR/events.json")
  [ "$N" != "0" ] && break
  echo "    not there yet ($i/18), waiting 30 s..."; sleep 30
done

echo "6/6 Who did it?"
python3 "$CLI_DIR/who_did_it.py" "$CLI_DIR/events.json"

echo
echo "Try next:"
echo "  aws cloudtrail lookup-events --lookup-attributes AttributeKey=ResourceName,AttributeValue=$SG --max-results 10"
echo "  aws s3 ls s3://$BUCKET/AWSLogs/$ACCOUNT_ID/CloudTrail/$AWS_REGION/ --recursive | head     # files after ~5-15 min"
echo "  After 1 hour: aws cloudtrail validate-logs --trail-arn $TRAIL_ARN --start-time \$(date -u -d '-2 hours' +%Y-%m-%dT%H:%M:%SZ)"
echo "Then Lab 3: ../../../03-aws-config/code/cli/config-lab.sh"
