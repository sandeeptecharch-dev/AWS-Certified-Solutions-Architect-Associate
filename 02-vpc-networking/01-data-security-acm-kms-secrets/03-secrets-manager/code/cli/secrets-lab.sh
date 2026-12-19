#!/usr/bin/env bash
# Lab 3: move a hard-coded DB password into Secrets Manager, simulate a rotation with
# staging labels, prove least privilege with the IAM policy simulator, and find reads in CloudTrail.
# 💰 Cost: $0.40/secret/month billed hourly (~$0.0006/hour) + $0.05 per 10,000 calls. Lab: < $0.01.
# Uses the Lab 2 key alias/shopfast-lab111 if it exists, else the AWS managed key aws/secretsmanager.
set -euo pipefail

REGION="${AWS_REGION:-ap-south-1}"
NAME="lab/orders/aurora"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
umask 077   # temp files with secrets readable only by you

if aws kms describe-key --region "$REGION" --key-id alias/shopfast-lab111 >/dev/null 2>&1; then
  KMS_KEY="alias/shopfast-lab111"
else
  KMS_KEY="alias/aws/secretsmanager"
fi
echo "Using KMS key: $KMS_KEY"

new_secret_json() {  # writes a JSON secret with a fresh 32-char password to $1
  local pw
  pw=$(aws secretsmanager get-random-password --region "$REGION" --password-length 32 \
       --exclude-punctuation --query RandomPassword --output text)
  printf '{"engine":"postgres","host":"shopfast-orders.cluster-abcdefghijkl.ap-south-1.rds.amazonaws.com","port":5432,"dbname":"orders","username":"orders_app","password":"%s"}' "$pw" > "$1"
}

echo "1/6 Create the secret (value from a file, never on the command line)"
new_secret_json "$WORK/v1.json"
SECRET_ARN=$(aws secretsmanager create-secret --region "$REGION" --name "$NAME" \
  --description "ShopFast lab 11.1: orders DB credentials" --kms-key-id "$KMS_KEY" \
  --secret-string "file://$WORK/v1.json" \
  --tags Key=Project,Value=shopfast-lab111 Key=Service,Value=orders \
  --query ARN --output text)
echo "SECRET_ARN=$SECRET_ARN" > .lab-secrets.env
echo "    $SECRET_ARN"

echo "2/6 Read it the way the app does (password masked)"
python3 get_secret.py --secret-id "$NAME" --region "$REGION"

echo "3/6 Simulate a rotation: new value as AWSPENDING, then promote it to AWSCURRENT"
new_secret_json "$WORK/v2.json"
NEW_VER=$(aws secretsmanager put-secret-value --region "$REGION" --secret-id "$NAME" \
  --secret-string "file://$WORK/v2.json" --version-stages AWSPENDING --query VersionId --output text)
OLD_VER=$(aws secretsmanager describe-secret --region "$REGION" --secret-id "$NAME" \
  --query 'VersionIdsToStages' --output json | python3 -c \
  'import json,sys; print(next(k for k,v in json.load(sys.stdin).items() if "AWSCURRENT" in v))')
# (a real rotation Lambda would now ALTER USER in the DB and test the login: setSecret + testSecret)
aws secretsmanager update-secret-version-stage --region "$REGION" --secret-id "$NAME" \
  --version-stage AWSCURRENT --move-to-version-id "$NEW_VER" --remove-from-version-id "$OLD_VER" >/dev/null
aws secretsmanager update-secret-version-stage --region "$REGION" --secret-id "$NAME" \
  --version-stage AWSPENDING --remove-from-version-id "$NEW_VER" >/dev/null

echo "4/6 Versions and labels after 'rotation'"
# shellcheck disable=SC2016  # backticks are a JMESPath literal, not shell
aws secretsmanager list-secret-version-ids --region "$REGION" --secret-id "$NAME" \
  --query 'Versions[].[VersionId,join(`,`,VersionStages)]' --output table

echo "5/6 Least privilege check with the IAM policy simulator (no role needed, free)"
sed "s|<SECRET_ARN>|$SECRET_ARN|" least-privilege-policy.json > "$WORK/policy.json"
OTHER_ARN="${SECRET_ARN%:secret:*}:secret:prod/payments/razorpay-api-key-AbCdEf"
for CASE in "secretsmanager:GetSecretValue|$SECRET_ARN" \
            "secretsmanager:GetSecretValue|$OTHER_ARN" \
            "secretsmanager:DeleteSecret|$SECRET_ARN" \
            "secretsmanager:PutSecretValue|$SECRET_ARN"; do
  ACTION="${CASE%%|*}"; RES="${CASE#*|}"
  DECISION=$(aws iam simulate-custom-policy --policy-input-list "file://$WORK/policy.json" \
    --action-names "$ACTION" --resource-arns "$RES" \
    --query 'EvaluationResults[0].EvalDecision' --output text)
  printf '    %-32s %-55s %s\n' "$ACTION" "${RES##*:secret:}" "$DECISION"
done

echo "6/6 Who read the secret? (CloudTrail needs ~5-15 minutes; re-run this command later)"
echo "    aws cloudtrail lookup-events --region $REGION --lookup-attributes AttributeKey=ResourceName,AttributeValue=$SECRET_ARN --query 'Events[].[EventTime,EventName,Username]' --output table"
echo "Cleanup: ./cleanup.sh"
