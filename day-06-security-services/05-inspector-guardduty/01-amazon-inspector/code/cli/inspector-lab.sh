#!/usr/bin/env bash
# Lab 1 (11.5): Amazon Inspector finds an old library in a Lambda function and an old container image.
#   - ECR enhanced scanning limited to the repository shopfast-lab115/checkout-api (scan on push)
#   - a Lambda function that ships requests 2.19.1 and urllib3 1.23 (known CVEs). It is never invoked.
#   - optional: an old Python base image pushed to ECR (needs Docker; skipped without it)
# 💰 COST: free in Inspector's 15-day trial. After it: $0.11 for the image + ~$0.0005 per hour
#    for EACH Lambda function in this account used in the last 90 days, not only the lab one.
# Prereqs: AWS CLI v2 signed in, python3 with pip, zip. Permissions for Inspector, ECR, Lambda, IAM.
set -euo pipefail

CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab115.env"
export AWS_REGION="${AWS_REGION:-ap-south-1}"
TAG="shopfast-lab115"
REPO="$TAG/checkout-api"
FUNC="$TAG-invoice-mailer"
ROLE="$TAG-invoice-mailer"
OLD_IMAGE="public.ecr.aws/docker/library/python:3.9.7-slim-buster" # 2021 image on an end-of-life Debian

if [ -f "$STATE_FILE" ]; then
  echo "State file exists: $STATE_FILE. Run ./cleanup.sh first."
  exit 1
fi
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
{
  echo "AWS_REGION=$AWS_REGION"
  echo "ACCOUNT_ID=$ACCOUNT_ID"
} > "$STATE_FILE"

echo "1/6 What is already switched on? (cleanup only turns off what this lab turned on)"
status_of() {
  aws inspector2 batch-get-account-status --account-ids "$ACCOUNT_ID" \
    --query "accounts[0].resourceState.$1.status" --output text
}
ECR_BEFORE=$(status_of ecr)
LAMBDA_BEFORE=$(status_of lambda)
echo "    ECR: $ECR_BEFORE   Lambda: $LAMBDA_BEFORE"
TO_ENABLE=()
[ "$ECR_BEFORE" = "ENABLED" ] || TO_ENABLE+=(ECR)
[ "$LAMBDA_BEFORE" = "ENABLED" ] || TO_ENABLE+=(LAMBDA)
echo "INSPECTOR_ENABLED_BY_LAB=\"${TO_ENABLE[*]:-}\"" >> "$STATE_FILE"

echo "2/6 ECR repository $REPO"
aws ecr create-repository --repository-name "$REPO" --tags "Key=Project,Value=$TAG" >/dev/null
echo "REPO=$REPO" >> "$STATE_FILE"

if [ "$ECR_BEFORE" != "ENABLED" ]; then
  echo "    Saving the registry scanning rules, then limiting enhanced scanning to the lab repository"
  aws ecr get-registry-scanning-configuration --query scanningConfiguration \
    > "$CLI_DIR/.ecr-scanning-before.json"
  aws ecr put-registry-scanning-configuration --scan-type ENHANCED \
    --rules "[{\"scanFrequency\":\"SCAN_ON_PUSH\",\"repositoryFilters\":[{\"filter\":\"$TAG/*\",\"filterType\":\"WILDCARD\"}]}]" >/dev/null
else
  echo "    Inspector already scans ECR here: leaving your registry rules alone."
  echo "    Check that a rule matches $REPO, or the image will not be scanned."
fi

echo "3/6 Turning Inspector on for: ${TO_ENABLE[*]:-nothing, already on}"
# One type at a time, with retries: Inspector refuses a request while another one is in progress.
for TYPE in ${TO_ENABLE[@]+"${TO_ENABLE[@]}"}; do
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    aws inspector2 enable --resource-types "$TYPE" >/dev/null || true
    STATUS=$(status_of "$(echo "$TYPE" | tr '[:upper:]' '[:lower:]')")
    [ "$STATUS" = "ENABLED" ] && break
    sleep 10
  done
  echo "    $TYPE: $STATUS"
done

echo "4/6 Lambda function with old libraries (requests 2.19.1, urllib3 1.23)"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
python3 -m pip install --quiet --no-deps --only-binary=:all: --target "$WORK/pkg" requests==2.19.1 urllib3==1.23
printf 'def handler(event, context):\n    return "never invoked in this lab"\n' > "$WORK/pkg/app.py"
(cd "$WORK/pkg" && zip -qr ../function.zip .)
aws iam create-role --role-name "$ROLE" --tags "Key=Project,Value=$TAG" \
  --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"lambda.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
echo "ROLE=$ROLE" >> "$STATE_FILE"
echo "    Waiting 15 s for the new role to be usable"
sleep 15
aws lambda create-function --function-name "$FUNC" --runtime python3.13 --architectures arm64 \
  --handler app.handler --role "arn:aws:iam::$ACCOUNT_ID:role/$ROLE" \
  --zip-file "fileb://$WORK/function.zip" --tags "Project=$TAG" --query FunctionArn --output text
echo "FUNC=$FUNC" >> "$STATE_FILE"

echo "5/6 Old container image (optional)"
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  REGISTRY="$ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com"
  aws ecr get-login-password | docker login --username AWS --password-stdin "$REGISTRY" >/dev/null
  docker pull --quiet --platform linux/amd64 "$OLD_IMAGE"
  docker tag "$OLD_IMAGE" "$REGISTRY/$REPO:2021-10"
  docker push --quiet "$REGISTRY/$REPO:2021-10"
else
  echo "    Docker is not running: skipped. The Lambda half of the lab still works."
fi

echo "6/6 Done. First findings usually take a few minutes. Then run:"
echo "    ./list-findings.sh"
