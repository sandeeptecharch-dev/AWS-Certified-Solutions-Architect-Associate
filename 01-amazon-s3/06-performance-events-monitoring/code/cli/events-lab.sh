#!/usr/bin/env bash
# Lab 3 (part 2): S3 event notifications → SQS for seller uploads (images/uploads/*.jpg),
# plus EventBridge on, then check key spread with prefix_spread.py.
# Needs the lab bucket from 4.1.1. 💰 Cost: free (SQS free tier, notifications are free).
# Cleanup: ./events-cleanup.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${LAB_ENV:-$HERE/../../../01-s3-fundamentals/code/cli/.lab41.env}"
[ -f "$ENV_FILE" ] || { echo "Run 01-s3-fundamentals/code/cli/s3-basics-lab.sh first."; exit 1; }
# shellcheck disable=SC1090
source "$ENV_FILE"
REGION="${REGION:-ap-south-1}"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
QUEUE="shopfast-lab41-uploads"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "1/5 SQS queue (encrypted with SSE-SQS)"
QURL=$(aws sqs create-queue --region "$REGION" --queue-name "$QUEUE" \
  --attributes SqsManagedSseEnabled=true,MessageRetentionPeriod=86400 \
  --tags Project=shopfast-lab41 --query QueueUrl --output text)
QARN="arn:aws:sqs:$REGION:$ACCOUNT_ID:$QUEUE"
echo "QUEUE_URL=$QURL" >> "$ENV_FILE"

echo "2/5 Queue policy: only S3, only from OUR bucket and account"
cat > "$WORK/qpolicy.json" <<JSON
{"Version":"2012-10-17","Statement":[{"Sid":"AllowS3FromLabBucket","Effect":"Allow",
 "Principal":{"Service":"s3.amazonaws.com"},"Action":"sqs:SendMessage","Resource":"$QARN",
 "Condition":{"ArnEquals":{"aws:SourceArn":"arn:aws:s3:::$BUCKET"},"StringEquals":{"aws:SourceAccount":"$ACCOUNT_ID"}}}]}
JSON
python3 -c 'import json,sys; print(json.dumps({"Policy": open(sys.argv[1]).read()}))' "$WORK/qpolicy.json" > "$WORK/attrs.json"
aws sqs set-queue-attributes --region "$REGION" --queue-url "$QURL" --attributes "file://$WORK/attrs.json"

echo "3/5 Bucket notification: ObjectCreated, prefix images/uploads/, suffix .jpg + EventBridge on"
cat > "$WORK/notif.json" <<JSON
{"QueueConfigurations":[{"Id":"uploads-to-sqs","QueueArn":"$QARN","Events":["s3:ObjectCreated:*"],
  "Filter":{"Key":{"FilterRules":[{"Name":"prefix","Value":"images/uploads/"},{"Name":"suffix","Value":".jpg"}]}}}],
 "EventBridgeConfiguration":{}}
JSON
aws s3api put-bucket-notification-configuration --bucket "$BUCKET" --notification-configuration "file://$WORK/notif.json"
# S3 sends an s3:TestEvent first; drop it
aws sqs purge-queue --region "$REGION" --queue-url "$QURL" 2>/dev/null || true
sleep 5

echo "4/5 Three sellers upload photos (+1 .png that must NOT trigger)"
for s in S-778 S-779 S-901; do
  head -c 5000 /dev/urandom > "$WORK/front.jpg"
  aws s3 cp "$WORK/front.jpg" "s3://$BUCKET/images/uploads/$s/front.jpg" --only-show-errors
done
aws s3 cp "$WORK/front.jpg" "s3://$BUCKET/images/uploads/S-778/logo.png" --only-show-errors
sleep 5
for _ in 1 2 3 4; do
  aws sqs receive-message --region "$REGION" --queue-url "$QURL" --max-number-of-messages 10 --wait-time-seconds 5 \
    --query 'Messages[].Body' --output json |
    python3 -c '
import json,sys
for body in json.load(sys.stdin) or []:
    for r in json.loads(body).get("Records", []):
        print("   ", r["eventName"], r["s3"]["object"]["key"], r["s3"]["object"]["size"], "bytes")'
done
echo "    (no logo.png line: the .jpg suffix filter skipped it)"

echo "5/5 Key spread check: would these keys survive 9 PM sale traffic?"
aws s3api list-objects-v2 --bucket "$BUCKET" --prefix images/ --query 'Contents[].Key' --output text | tr '\t' '\n' > "$WORK/keys.txt"
python3 "$HERE/prefix_spread.py" --keys "$WORK/keys.txt" --depth 3 --peak-writes 2000
