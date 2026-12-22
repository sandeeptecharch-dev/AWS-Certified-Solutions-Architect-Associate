#!/usr/bin/env bash
# Create or update the lab web ACL.
#   ./waf-mode.sh count                  rules only watch (like a new guard on his first day)
#   ./waf-mode.sh block                  rules block
#   ./waf-mode.sh block --fix-uploads    block, but allow big bodies on /api/reviews/photos (false-positive fix)
# Uses rules.py to build the rules JSON, so the Console, CLI and notes all show the same rules.
set -euo pipefail
CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab113.env"
MODE="${1:-}"
case "$MODE" in count|block) ;; *) echo "Usage: $0 count|block [--fix-uploads]"; exit 1 ;; esac
[ -f "$STATE_FILE" ] || { echo "Run waf-lab.sh first."; exit 1; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION
NAME="shopfast-lab113"
# AWS CLI v2 expects base64 in binary fields such as SearchString. This flag lets us send plain text.
RAW="--cli-binary-format=raw-in-base64-out"
RULES="$CLI_DIR/.rules.json"
python3 "$CLI_DIR/rules.py" --mode "$MODE" ${2:+"$2"} > "$RULES"
VIS="SampledRequestsEnabled=true,CloudWatchMetricsEnabled=true,MetricName=$NAME"

# How much of the 5,000 WCU limit (1,500 included in the basic price) do these rules use?
WCU=$(aws wafv2 check-capacity "$RAW" --scope REGIONAL --rules "file://$RULES" --query Capacity --output text)
echo "Rules need $WCU WCU"

if [ -z "${ACL_ID:-}" ]; then
  read -r ACL_ID ACL_ARN < <(aws wafv2 create-web-acl "$RAW" --name "$NAME" --scope REGIONAL --default-action 'Allow={}' \
    --rules "file://$RULES" --visibility-config "$VIS" --tags "Key=Project,Value=$NAME" \
    --query 'Summary.[Id,ARN]' --output text)
  { echo "ACL_ID=$ACL_ID"; echo "ACL_ARN=$ACL_ARN"; } >> "$STATE_FILE"
  echo "Created web ACL $NAME in $MODE mode"
else
  # The lock token stops two people from overwriting each other's change
  LOCK=$(aws wafv2 get-web-acl --name "$NAME" --scope REGIONAL --id "$ACL_ID" --query LockToken --output text)
  aws wafv2 update-web-acl "$RAW" --name "$NAME" --scope REGIONAL --id "$ACL_ID" --lock-token "$LOCK" \
    --default-action 'Allow={}' --rules "file://$RULES" --visibility-config "$VIS" >/dev/null
  echo "Updated web ACL $NAME to $MODE mode ${2:-}. Wait about a minute for it to reach every WAF node."
fi
