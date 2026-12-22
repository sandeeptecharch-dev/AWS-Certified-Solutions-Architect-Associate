#!/usr/bin/env bash
# Saves the active findings of the lab repository and lab function, then ranks them.
# 💰 Free: reading findings costs nothing.
set -euo pipefail
CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab115.env"
[ -f "$STATE_FILE" ] || { echo "Run ./inspector-lab.sh first."; exit 1; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION
OUT="$CLI_DIR/.findings.json"

echo "Is each lab resource being scanned?"
aws inspector2 list-coverage \
  --filter-criteria "{\"lambdaFunctionName\":[{\"comparison\":\"EQUALS\",\"value\":\"$FUNC\"}]}" \
  --query 'coveredResources[].[resourceType,scanStatus.statusCode,scanStatus.reason]' --output text
aws inspector2 list-coverage \
  --filter-criteria "{\"ecrRepositoryName\":[{\"comparison\":\"EQUALS\",\"value\":\"$REPO\"}]}" \
  --query 'coveredResources[].[resourceType,scanStatus.statusCode,scanStatus.reason]' --output text

# Two queries, because different filter fields are joined with AND.
aws inspector2 list-findings --filter-criteria \
  "{\"findingStatus\":[{\"comparison\":\"EQUALS\",\"value\":\"ACTIVE\"}],\"lambdaFunctionName\":[{\"comparison\":\"EQUALS\",\"value\":\"$FUNC\"}]}" \
  --output json > "$OUT.lambda"
aws inspector2 list-findings --filter-criteria \
  "{\"findingStatus\":[{\"comparison\":\"EQUALS\",\"value\":\"ACTIVE\"}],\"ecrImageRepositoryName\":[{\"comparison\":\"EQUALS\",\"value\":\"$REPO\"}]}" \
  --output json > "$OUT.ecr"
python3 -c 'import json,sys
rows=[f for p in sys.argv[2:] for f in json.load(open(p)).get("findings",[])]
json.dump({"findings":rows},open(sys.argv[1],"w"))' "$OUT" "$OUT.lambda" "$OUT.ecr"
rm -f "$OUT.lambda" "$OUT.ecr"

echo
python3 "$CLI_DIR/inspector_triage.py" rank --file "$OUT" --top 15
