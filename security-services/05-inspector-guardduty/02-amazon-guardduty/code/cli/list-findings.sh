#!/usr/bin/env bash
# Saves the newest GuardDuty findings and prints them in the order a human should look at them.
# 💰 Free: reading findings costs nothing.
set -euo pipefail
CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab115.env"
[ -f "$STATE_FILE" ] || { echo "Run ./guardduty-lab.sh first."; exit 1; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION
OUT="$CLI_DIR/.findings.json"

read -r -a IDS <<< "$(aws guardduty list-findings --detector-id "$DETECTOR" --max-results 50 --no-paginate \
  --finding-criteria '{"Criterion":{"service.archived":{"Eq":["false"]}}}' \
  --sort-criteria '{"AttributeName":"updatedAt","OrderBy":"DESC"}' \
  --query 'FindingIds[]' --output text | tr '\n\t' '  ')"
if [ "${#IDS[@]}" -eq 0 ]; then
  echo "No findings yet. Sample findings take a minute; real ones can take 15 to 60 minutes."
  exit 0
fi
aws guardduty get-findings --detector-id "$DETECTOR" --finding-ids "${IDS[@]}" --output json > "$OUT"
python3 "$CLI_DIR/guardduty_triage.py" list --file "$OUT"
