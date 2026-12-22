#!/usr/bin/env bash
# Lab 3 (11.3): close the back door. The ALB should answer only when CloudFront sends a secret header.
#   ./origin-lock.sh lock      default answer = 403, requests with the secret header = 200
#   ./origin-lock.sh unlock    back to Lab 1 behaviour
# In this lab curl plays the role of CloudFront, so there is no distribution to pay or wait for.
# 💰 No extra cost: it only changes the Lab 1 ALB listener. Lab 1 cleanup.sh removes everything.
set -euo pipefail
CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/../../../01-aws-waf/code/cli/.lab113.env"
[ -f "$STATE_FILE" ] || { echo "Run Lab 1 first (01-aws-waf/code/cli/waf-lab.sh)."; exit 1; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION

forget() { sed -i.bak -e '/^ORIGIN_SECRET=/d' -e '/^ORIGIN_RULE=/d' "$STATE_FILE" && rm -f "$STATE_FILE.bak"; }
fixed() { printf 'Type=fixed-response,FixedResponseConfig={StatusCode=%s,ContentType=text/plain,MessageBody="%s"}' "$1" "$2"; }

case "${1:-}" in
  lock)
    [ -n "${ORIGIN_RULE:-}" ] && { echo "Already locked."; exit 0; }
    SECRET=$(openssl rand -hex 24)
    # Rule first, default action second: the shop never goes down in between
    RULE=$(aws elbv2 create-rule --listener-arn "$LISTENER" --priority 10 --tags Key=Project,Value=shopfast-lab113 \
      --conditions "[{\"Field\":\"http-header\",\"HttpHeaderConfig\":{\"HttpHeaderName\":\"X-Origin-Verify\",\"Values\":[\"$SECRET\"]}}]" \
      --actions "$(fixed 200 'ShopFast lab: welcome, CloudFront')" --query 'Rules[0].RuleArn' --output text)
    { echo "ORIGIN_SECRET=$SECRET"; echo "ORIGIN_RULE=$RULE"; } >> "$STATE_FILE"
    aws elbv2 modify-listener --listener-arn "$LISTENER" --default-actions "$(fixed 403 'Direct access denied')" >/dev/null
    sleep 10
    echo "Attacker, direct to the ALB:  $(curl -s -o /dev/null -w '%{http_code}' "http://$ALB_DNS/")   (expected 403)"
    echo "CloudFront, with the header:  $(curl -s -o /dev/null -w '%{http_code}' -H "X-Origin-Verify: $SECRET" "http://$ALB_DNS/")   (expected 200)"
    echo "In production: HTTPS only, the secret in Secrets Manager, rotated, plus the CloudFront prefix list on the SG."
    ;;
  unlock)
    aws elbv2 modify-listener --listener-arn "$LISTENER" --default-actions "$(fixed 200 'ShopFast lab: hello from the origin')" >/dev/null
    [ -n "${ORIGIN_RULE:-}" ] && aws elbv2 delete-rule --rule-arn "$ORIGIN_RULE"
    forget
    echo "Unlocked."
    ;;
  *) echo "Usage: $0 lock|unlock"; exit 1 ;;
esac
