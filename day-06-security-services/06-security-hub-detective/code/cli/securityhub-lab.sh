#!/usr/bin/env bash
# Labs 1 and 2 (11.6): Security Hub CSPM with harmless SAMPLE findings.
#   ./securityhub-lab.sh enable      turn on Security Hub CSPM (no standards, so no paid checks)
#   ./securityhub-lab.sh import      import the 8 findings from sample-findings.json into YOUR account
#   ./securityhub-lab.sh automate    insight + 2 automation rules + "Investigate" button -> EventBridge -> SNS
#   ./securityhub-lab.sh status      show the sample findings
# 💰 COST: $0 expected. Security Hub CSPM has a 30-day trial, no standards are enabled here, and the
#    first 10,000 ingested findings a month are free. SNS email: first 1,000 a month are free.
# Every sample finding has [SAMPLE] in its title. If this account sends Security Hub findings to a
# pager or SIEM, use a sandbox account: the samples will show up there too.
set -euo pipefail

export AWS_REGION="${AWS_REGION:-ap-south-1}"
export AWS_DEFAULT_REGION="$AWS_REGION" # AWS CLI v1 only reads this one
CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab116.env"
PREFIX="shopfast-lab116"
ACTION="${1:-help}"

[ "$ACTION" = "help" ] && { sed -n '2,10p' "$0"; exit 0; }
ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
touch "$STATE_FILE"
# shellcheck disable=SC1090
source "$STATE_FILE"

if [ -n "${LAB_REGION:-}" ] && [ "$LAB_REGION" != "$AWS_REGION" ]; then
  echo "This lab was started in $LAB_REGION. Run: export AWS_REGION=$LAB_REGION"; exit 1
fi
if [ -n "${LAB_ACCOUNT:-}" ] && [ "$LAB_ACCOUNT" != "$ACCOUNT_ID" ]; then
  echo "This lab was started in account $LAB_ACCOUNT, but you are signed in to $ACCOUNT_ID."; exit 1
fi

save() { echo "$1=$2" >> "$STATE_FILE"; }
need_hub() { [ -n "${HUB_READY:-}" ] || { echo "Run ./securityhub-lab.sh enable first."; exit 1; }; }

enable() {
  [ -n "${HUB_READY:-}" ] && { echo "Already done."; return; }
  if aws securityhub describe-hub >/dev/null 2>&1; then
    echo "Security Hub CSPM is already on. The lab will reuse it, and cleanup will NOT turn it off."
  else
    echo "Turning on Security Hub CSPM with no standards"
    aws securityhub enable-security-hub --no-enable-default-standards \
      --control-finding-generator SECURITY_CONTROL --tags "Project=$PREFIX"
    save HUB_CREATED yes
  fi
  save LAB_REGION "$AWS_REGION"
  save LAB_ACCOUNT "$ACCOUNT_ID"
  save HUB_READY yes
}

import() {
  need_hub
  NOW="$(date -u +%Y-%m-%dT%H:%M:%S.000Z)"
  # Put your account ID, your Region and the current time into the sample file.
  sed -e "s/111122223333/$ACCOUNT_ID/g" -e "s/ap-south-1/$AWS_REGION/g" \
      -e "s/2026-12-18T20:10:00.000Z/$NOW/g" "$CLI_DIR/sample-findings.json" > "$CLI_DIR/.findings.json"
  [ -n "${SAMPLES_IMPORTED:-}" ] || save SAMPLES_IMPORTED yes
  aws securityhub batch-import-findings --cli-input-json "file://$CLI_DIR/.findings.json" \
    --query '{Imported:SuccessCount,Failed:FailedCount,Errors:FailedFindings}'
}

automate() {
  need_hub
  if [ -z "${INSIGHT_ARN:-}" ]; then
    echo "1/5 Insight: sample findings grouped by resource"
    ARN="$(aws securityhub create-insight --name "$PREFIX: open findings by resource" --group-by-attribute ResourceId \
      --filters "{\"GeneratorId\":[{\"Value\":\"$PREFIX\",\"Comparison\":\"PREFIX\"}],\"WorkflowStatus\":[{\"Value\":\"NEW\",\"Comparison\":\"EQUALS\"}]}" \
      --query InsightArn --output text)"
    save INSIGHT_ARN "$ARN"
  fi

  if [ -z "${RULE_RAISE:-}" ]; then
    echo "2/5 Automation rule: HIGH on orders-api becomes CRITICAL"
    ARN="$(aws securityhub create-automation-rule --rule-name "$PREFIX-raise-orders-api" --rule-order 1 --rule-status ENABLED \
      --description "Lab: HIGH on App=orders-api becomes CRITICAL" --tags "Project=$PREFIX" \
      --criteria "{\"GeneratorId\":[{\"Value\":\"$PREFIX\",\"Comparison\":\"PREFIX\"}],\"SeverityLabel\":[{\"Value\":\"HIGH\",\"Comparison\":\"EQUALS\"}],\"ResourceTags\":[{\"Key\":\"App\",\"Value\":\"orders-api\",\"Comparison\":\"EQUALS\"}]}" \
      --actions '[{"Type":"FINDING_FIELDS_UPDATE","FindingFieldsUpdate":{"Severity":{"Label":"CRITICAL"},"Note":{"Text":"Raised: business-critical app","UpdatedBy":"lab116"}}}]' \
      --query RuleArn --output text)"
    save RULE_RAISE "$ARN"
  fi

  if [ -z "${RULE_SUPPRESS:-}" ]; then
    echo "3/5 Automation rule: LOW in dev becomes SUPPRESSED"
    ARN="$(aws securityhub create-automation-rule --rule-name "$PREFIX-suppress-dev" --rule-order 10 --rule-status ENABLED \
      --description "Lab: LOW on Environment=dev is suppressed" --tags "Project=$PREFIX" \
      --criteria "{\"GeneratorId\":[{\"Value\":\"$PREFIX\",\"Comparison\":\"PREFIX\"}],\"SeverityLabel\":[{\"Value\":\"LOW\",\"Comparison\":\"EQUALS\"}],\"ResourceTags\":[{\"Key\":\"Environment\",\"Value\":\"dev\",\"Comparison\":\"EQUALS\"}]}" \
      --actions '[{"Type":"FINDING_FIELDS_UPDATE","FindingFieldsUpdate":{"Workflow":{"Status":"SUPPRESSED"},"Note":{"Text":"Accepted risk: low severity in dev","UpdatedBy":"lab116"}}}]' \
      --query RuleArn --output text)"
    save RULE_SUPPRESS "$ARN"
  fi

  if [ -z "${ACTION_ARN:-}" ]; then
    echo "4/5 Custom action: the Investigate button"
    ARN="$(aws securityhub create-action-target --name Investigate --id Lab116Investigate \
      --description "Lab: send this finding to on-call" --query ActionTargetArn --output text)"
    save ACTION_ARN "$ARN"
    ACTION_ARN="$ARN"
  fi

  if [ -z "${TOPIC_ARN:-}" ]; then
    echo "5/5 SNS topic and EventBridge rule"
    TOPIC_ARN="$(aws sns create-topic --name "$PREFIX-findings" --tags "Key=Project,Value=$PREFIX" --query TopicArn --output text)"
    save TOPIC_ARN "$TOPIC_ARN"
    RULE_ARN="$(aws events put-rule --name "$PREFIX-investigate" --tags "Key=Project,Value=$PREFIX" --query RuleArn --output text \
      --event-pattern "{\"source\":[\"aws.securityhub\"],\"detail-type\":[\"Security Hub Findings - Custom Action\"],\"resources\":[\"$ACTION_ARN\"]}")"
    aws sns set-topic-attributes --topic-arn "$TOPIC_ARN" --attribute-name Policy --attribute-value \
      "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"AllowLabRule\",\"Effect\":\"Allow\",\"Principal\":{\"Service\":\"events.amazonaws.com\"},\"Action\":\"sns:Publish\",\"Resource\":\"$TOPIC_ARN\",\"Condition\":{\"ArnEquals\":{\"aws:SourceArn\":\"$RULE_ARN\"}}}]}"
    aws events put-targets --rule "$PREFIX-investigate" --targets "Id=sns,Arn=$TOPIC_ARN" --query FailedEntryCount --output text
  fi

  if [ -n "${EMAIL:-}" ]; then
    aws sns subscribe --topic-arn "$TOPIC_ARN" --protocol email --notification-endpoint "$EMAIL" --output text
    echo "Open your inbox and confirm the subscription."
  else
    echo "No email set. To get the alert, run: EMAIL=you@example.com ./securityhub-lab.sh automate"
  fi
  echo "Now run ./securityhub-lab.sh import again: rules act on findings that are new or updated."
}

status() {
  need_hub
  aws securityhub get-findings \
    --filters "{\"GeneratorId\":[{\"Value\":\"$PREFIX\",\"Comparison\":\"PREFIX\"}],\"RecordState\":[{\"Value\":\"ACTIVE\",\"Comparison\":\"EQUALS\"}]}" \
    --query 'sort_by(Findings,&Id)[].[Severity.Label,Workflow.Status,Title]' --output table
}

case "$ACTION" in
  enable) enable ;;
  import) import ;;
  automate) automate ;;
  status) status ;;
  *) sed -n '2,10p' "$0"; exit 1 ;;
esac
