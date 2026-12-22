#!/usr/bin/env bash
# Lab 2 (11.5): turn GuardDuty on, create sample findings, and get an alert for the serious ones.
#   - detector (reuses yours if it exists); only the foundational sources + S3 Protection for a new one
#   - EventBridge rule: severity >= 7 → SNS topic → your email
#   - 5 sample findings (fake data, no attack happens)
# 💰 COST: a new detector is free for 30 days, then $4.40 per million CloudTrail events and
#    $1.10 per GB of flow/DNS logs. Sample findings, SNS email and the rule: free at this size.
# Usage: ./guardduty-lab.sh [you@example.com]
set -euo pipefail

CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab115.env"
export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG="shopfast-lab115"
EMAIL="${1:-}"

if [ -f "$STATE_FILE" ]; then
  echo "State file exists: $STATE_FILE. Run ./cleanup.sh first."
  exit 1
fi
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
{
  echo "AWS_REGION=$AWS_REGION"
  echo "ACCOUNT_ID=$ACCOUNT_ID"
} > "$STATE_FILE"

echo "1/4 Detector (one per account per Region)"
DETECTOR=$(aws guardduty list-detectors --query 'DetectorIds[0]' --output text)
if [ "$DETECTOR" = "None" ] || [ -z "$DETECTOR" ]; then
  # Say on/off for each plan, so there are fewer surprises when the trial ends.
  DETECTOR=$(aws guardduty create-detector --enable \
    --finding-publishing-frequency FIFTEEN_MINUTES \
    --features Name=S3_DATA_EVENTS,Status=ENABLED \
               Name=EKS_AUDIT_LOGS,Status=DISABLED \
               Name=EBS_MALWARE_PROTECTION,Status=DISABLED \
               Name=RDS_LOGIN_EVENTS,Status=DISABLED \
               Name=LAMBDA_NETWORK_LOGS,Status=DISABLED \
               Name=RUNTIME_MONITORING,Status=DISABLED \
    --tags "Project=$TAG" --query DetectorId --output text)
  echo "DETECTOR_CREATED=yes" >> "$STATE_FILE"
  echo "    Created $DETECTOR"
else
  echo "    Reusing $DETECTOR (cleanup will leave it on)"
fi
echo "DETECTOR=$DETECTOR" >> "$STATE_FILE"
echo "    What is on (each protection plan is billed separately after its trial):"
aws guardduty get-detector --detector-id "$DETECTOR" \
  --query "Features[?Status=='ENABLED'].Name" --output text

echo "2/4 SNS topic"
TOPIC_ARN=$(aws sns create-topic --name "$TAG-guardduty" --tags "Key=Project,Value=$TAG" --query TopicArn --output text)
echo "TOPIC_ARN=$TOPIC_ARN" >> "$STATE_FILE"
if [ -n "$EMAIL" ]; then
  aws sns subscribe --topic-arn "$TOPIC_ARN" --protocol email --notification-endpoint "$EMAIL" >/dev/null
  echo "    Confirm the subscription in your inbox NOW, before step 4 sends findings."
  read -r -p "    Press Enter when confirmed " _
fi

echo "3/4 EventBridge rule: severity 7 or higher"
RULE="$TAG-guardduty-high"
RULE_ARN=$(aws events put-rule --name "$RULE" --tags "Key=Project,Value=$TAG" \
  --event-pattern '{"source":["aws.guardduty"],"detail-type":["GuardDuty Finding"],"detail":{"severity":[{"numeric":[">=",7]}]}}' \
  --query RuleArn --output text)
echo "RULE=$RULE" >> "$STATE_FILE"
aws sns set-topic-attributes --topic-arn "$TOPIC_ARN" --attribute-name Policy --attribute-value \
  "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"OnlyThisRule\",\"Effect\":\"Allow\",\"Principal\":{\"Service\":\"events.amazonaws.com\"},\"Action\":\"sns:Publish\",\"Resource\":\"$TOPIC_ARN\",\"Condition\":{\"ArnEquals\":{\"aws:SourceArn\":\"$RULE_ARN\"}}}]}"
aws events put-targets --rule "$RULE" --targets "Id=sns,Arn=$TOPIC_ARN" --query FailedEntryCount --output text

echo "4/4 Sample findings (the title starts with [SAMPLE])"
aws guardduty create-sample-findings --detector-id "$DETECTOR" --finding-types \
  'CryptoCurrency:EC2/BitcoinTool.B!DNS' \
  'UnauthorizedAccess:IAMUser/InstanceCredentialExfiltration.OutsideAWS' \
  'UnauthorizedAccess:EC2/SSHBruteForce' \
  'Stealth:IAMUser/CloudTrailLoggingDisabled' \
  'AttackSequence:IAM/CompromisedCredentials'

echo "Done. Next: ./list-findings.sh"
