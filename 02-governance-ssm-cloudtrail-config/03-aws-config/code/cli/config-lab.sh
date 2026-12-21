#!/usr/bin/env bash
# Lab 3 (11.2): AWS Config catches the open port 22 from Lab 2, shows its history, and fixes it.
#   - Config recorder for 5 resource types only (cheap), delivery channel to S3
#   - rules: restricted-ssh (INCOMING_SSH_DISABLED) and required-tags (REQUIRED_TAGS)
#   - remediation: SSM Automation AWS-DisableIncomingSSHOnPort22 (run once, by hand)
#   - timeline of the security group with get-resource-config-history
# 💰 COST: ~$0.003 per configuration item (a few dozen in this lab) + $0.001 per rule evaluation
#    + $0.002 per Automation step (2-3 steps) + S3 cents. Expect well under $0.50.
#    The recorder keeps billing for every change until ./cleanup.sh stops it.
# Prereqs: Labs 1 and 2 done (.lab112.env, port 22 open on the lab SG). Permission for Config, IAM, S3, SSM.
set -euo pipefail

CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/../../../01-systems-manager/code/cli/.lab112.env"
[ -f "$STATE_FILE" ] || { echo "Run Lab 1 first (01-systems-manager/code/cli/ssm-lab.sh)."; exit 1; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION
BUCKET="shopfast-lab112-config-${ACCOUNT_ID}-${AWS_REGION}"
REM_ROLE="shopfast-lab112-config-remediation"

echo "0/8 Is there already a configuration recorder? (only ONE customer-managed recorder per Region)"
EXISTING=$(aws configservice describe-configuration-recorders --query 'length(ConfigurationRecorders)' --output text)
if [ "$EXISTING" != "0" ]; then
  echo "    Yes: reusing it. This lab will only add 2 rules (and remove them in cleanup)."
  echo "    Make sure it records AWS::EC2::SecurityGroup, or the rule has nothing to evaluate."
  echo "CONFIG_REUSED=yes" >> "$STATE_FILE"
else
  echo "1/8 Service-linked role AWSServiceRoleForConfig (fine if it already exists)"
  aws iam create-service-linked-role --aws-service-name config.amazonaws.com >/dev/null 2>&1 || true

  echo "2/8 Config bucket $BUCKET"
  aws s3api create-bucket --bucket "$BUCKET" --create-bucket-configuration "LocationConstraint=$AWS_REGION" >/dev/null
  aws s3api put-public-access-block --bucket "$BUCKET" --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
  aws s3api put-bucket-tagging --bucket "$BUCKET" --tagging "TagSet=[{Key=Project,Value=shopfast-lab112}]"
  echo "CONFIG_BUCKET=$BUCKET" >> "$STATE_FILE"
  cat > "$CLI_DIR/.config-bucket-policy.json" <<POLICY
{
  "Version": "2012-10-17",
  "Statement": [
    {"Sid": "AWSConfigBucketPermissionsCheck", "Effect": "Allow", "Principal": {"Service": "config.amazonaws.com"},
     "Action": ["s3:GetBucketAcl", "s3:ListBucket"], "Resource": "arn:aws:s3:::$BUCKET",
     "Condition": {"StringEquals": {"aws:SourceAccount": "$ACCOUNT_ID"}}},
    {"Sid": "AWSConfigBucketDelivery", "Effect": "Allow", "Principal": {"Service": "config.amazonaws.com"},
     "Action": "s3:PutObject", "Resource": "arn:aws:s3:::$BUCKET/config/AWSLogs/$ACCOUNT_ID/Config/*",
     "Condition": {"StringEquals": {"s3:x-amz-acl": "bucket-owner-full-control", "aws:SourceAccount": "$ACCOUNT_ID"}}},
    {"Sid": "DenyInsecureTransport", "Effect": "Deny", "Principal": "*", "Action": "s3:*",
     "Resource": ["arn:aws:s3:::$BUCKET", "arn:aws:s3:::$BUCKET/*"],
     "Condition": {"Bool": {"aws:SecureTransport": "false"}}}
  ]
}
POLICY
  aws s3api put-bucket-policy --bucket "$BUCKET" --policy "file://$CLI_DIR/.config-bucket-policy.json"

  echo "3/8 Recorder: 5 resource types, continuous; delivery channel; start"
  aws configservice put-configuration-recorder --configuration-recorder \
    "name=default,roleARN=arn:aws:iam::${ACCOUNT_ID}:role/aws-service-role/config.amazonaws.com/AWSServiceRoleForConfig" \
    --recording-group '{"allSupported":false,"includeGlobalResourceTypes":false,"recordingStrategy":{"useOnly":"INCLUSION_BY_RESOURCE_TYPES"},"resourceTypes":["AWS::EC2::SecurityGroup","AWS::EC2::Instance","AWS::EC2::Volume","AWS::S3::Bucket","AWS::CloudTrail::Trail"]}' \
    --recording-mode '{"recordingFrequency":"CONTINUOUS"}'
  aws configservice put-delivery-channel --delivery-channel \
    "name=default,s3BucketName=$BUCKET,s3KeyPrefix=config,configSnapshotDeliveryProperties={deliveryFrequency=TwentyFour_Hours}"
  aws configservice start-configuration-recorder --configuration-recorder-name default
  echo "CONFIG_RECORDER=default" >> "$STATE_FILE"
  aws configservice describe-configuration-recorder-status \
    --query 'ConfigurationRecordersStatus[0].{Recording:recording,LastStatus:lastStatus}' --output table
fi

echo "4/8 Rules: restricted-ssh and required-tags (Project, Environment)"
aws configservice put-config-rule --config-rule '{
  "ConfigRuleName": "shopfast-lab112-restricted-ssh",
  "Source": {"Owner": "AWS", "SourceIdentifier": "INCOMING_SSH_DISABLED"},
  "Scope": {"ComplianceResourceTypes": ["AWS::EC2::SecurityGroup"]}}'
aws configservice put-config-rule --config-rule '{
  "ConfigRuleName": "shopfast-lab112-required-tags",
  "Source": {"Owner": "AWS", "SourceIdentifier": "REQUIRED_TAGS"},
  "InputParameters": "{\"tag1Key\":\"Project\",\"tag2Key\":\"Environment\"}",
  "Scope": {"ComplianceResourceTypes": ["AWS::EC2::SecurityGroup","AWS::EC2::Instance","AWS::S3::Bucket"]}}'
echo "CONFIG_RULES=shopfast-lab112-restricted-ssh,shopfast-lab112-required-tags" >> "$STATE_FILE"

echo "5/8 Waiting for the recorder to capture resources and the rules to evaluate (2-6 minutes)..."
for i in $(seq 1 24); do
  STATUS=$(aws configservice get-compliance-details-by-config-rule --config-rule-name shopfast-lab112-restricted-ssh \
    --query "EvaluationResults[?EvaluationResultIdentifier.EvaluationResultQualifier.ResourceId=='$SG'].ComplianceType | [0]" \
    --output text 2>/dev/null || true)
  [ "$STATUS" = "NON_COMPLIANT" ] || [ "$STATUS" = "COMPLIANT" ] && break
  [ "$i" = "6" ] && aws configservice start-config-rules-evaluation --config-rule-names shopfast-lab112-restricted-ssh >/dev/null 2>&1 || true
  echo "    not evaluated yet ($i/24), waiting 15 s..."; sleep 15
done
echo "    $SG is: ${STATUS:-unknown}   (expected NON_COMPLIANT: Lab 2 opened port 22 to 0.0.0.0/0)"
python3 "$CLI_DIR/config_report.py" report --region "$AWS_REGION" --prefix shopfast-lab112 || true

echo "6/8 Remediation role for SSM Automation (trusts ssm.amazonaws.com, can only revoke SG rules)"
aws iam create-role --role-name "$REM_ROLE" --tags "Key=Project,Value=shopfast-lab112" \
  --assume-role-policy-document "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Principal\":{\"Service\":\"ssm.amazonaws.com\"},\"Action\":\"sts:AssumeRole\",\"Condition\":{\"StringEquals\":{\"aws:SourceAccount\":\"$ACCOUNT_ID\"}}}]}" >/dev/null
aws iam put-role-policy --role-name "$REM_ROLE" --policy-name revoke-open-ssh --policy-document \
  '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["ec2:DescribeSecurityGroups","ec2:RevokeSecurityGroupIngress"],"Resource":"*"}]}'
echo "CONFIG_REM_ROLE=$REM_ROLE" >> "$STATE_FILE"
echo "    waiting 10 s for IAM..."; sleep 10

echo "7/8 Attach the remediation (manual mode) and run it for $SG"
aws configservice put-remediation-configurations --remediation-configurations "[{
  \"ConfigRuleName\": \"shopfast-lab112-restricted-ssh\",
  \"TargetType\": \"SSM_DOCUMENT\", \"TargetId\": \"AWS-DisableIncomingSSHOnPort22\",
  \"Parameters\": {
    \"AutomationAssumeRole\": {\"StaticValue\": {\"Values\": [\"arn:aws:iam::${ACCOUNT_ID}:role/${REM_ROLE}\"]}},
    \"SecurityGroupIds\": {\"ResourceValue\": {\"Value\": \"RESOURCE_ID\"}}},
  \"Automatic\": false}]" --query 'FailedBatches' --output text
aws configservice start-remediation-execution --config-rule-name shopfast-lab112-restricted-ssh \
  --resource-keys "resourceType=AWS::EC2::SecurityGroup,resourceId=$SG" --query 'FailedItems' --output text
sleep 30
aws configservice describe-remediation-execution-status --config-rule-name shopfast-lab112-restricted-ssh \
  --query 'RemediationExecutionStatuses[0].{State:State,Steps:StepDetails[].Name}' --output json
aws ec2 describe-security-groups --group-ids "$SG" --query 'SecurityGroups[0].IpPermissions' --output json
echo "    (an empty list [] = port 22 is closed again)"

echo "8/8 The security group's history, as AWS Config recorded it (relatedEvents = CloudTrail event IDs, may be empty)"
# shellcheck disable=SC2016  # backticks are a JMESPath literal, not shell
aws configservice get-resource-config-history --resource-type AWS::EC2::SecurityGroup --resource-id "$SG" \
  --query 'configurationItems[].{Captured:configurationItemCaptureTime,Status:configurationItemStatus,CloudTrailEvents:join(`,`, relatedEvents)}' \
  --output table

echo
echo "Re-check compliance in ~5 minutes:"
echo "  aws configservice start-config-rules-evaluation --config-rule-names shopfast-lab112-restricted-ssh"
echo "  python3 config_report.py report --region $AWS_REGION --prefix shopfast-lab112"
echo "Advanced query (free): aws configservice select-resource-config --expression \"SELECT resourceId, tags WHERE resourceType = 'AWS::EC2::SecurityGroup'\""
echo "Cleanup order: ./cleanup.sh → ../../../02-cloudtrail/code/cli/cleanup.sh → ../../../01-systems-manager/code/cli/cleanup.sh"
