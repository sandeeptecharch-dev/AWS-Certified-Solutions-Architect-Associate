#!/usr/bin/env bash
# 🧹 Lab 1 cleanup: function, role, repository, then Inspector and the ECR scanning rules
# back to how they were. Run it LAST (after 02-amazon-guardduty/code/cli/cleanup.sh).
set -euo pipefail
CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab115.env"
[ -f "$STATE_FILE" ] || { echo "No state file, nothing to clean."; exit 0; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION

if [ -n "${FUNC:-}" ]; then
  echo "Deleting function $FUNC"
  aws lambda delete-function --function-name "$FUNC" >/dev/null || true
fi
if [ -n "${ROLE:-}" ]; then
  echo "Deleting role $ROLE"
  aws iam delete-role --role-name "$ROLE" || true
fi
if [ -n "${REPO:-}" ]; then
  echo "Deleting repository $REPO and its images"
  aws ecr delete-repository --repository-name "$REPO" --force >/dev/null || true
fi

if [ -n "${INSPECTOR_ENABLED_BY_LAB:-}" ]; then
  echo "Turning Inspector off for: $INSPECTOR_ENABLED_BY_LAB (this lab turned it on)"
  read -r -a TYPES <<< "$INSPECTOR_ENABLED_BY_LAB"
  aws inspector2 disable --resource-types "${TYPES[@]}" --query 'accounts[].status' --output text || true
fi

BEFORE="$CLI_DIR/.ecr-scanning-before.json"
if [ -f "$BEFORE" ]; then
  echo "Restoring the ECR registry scanning rules"
  SCAN_TYPE=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["scanType"])' "$BEFORE")
  RULES=$(python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1])).get("rules",[])))' "$BEFORE")
  if aws ecr put-registry-scanning-configuration --scan-type "$SCAN_TYPE" --rules "$RULES" >/dev/null; then
    rm -f "$BEFORE"
  else
    echo "Could not restore the rules. They are saved in $BEFORE: run cleanup.sh again in a few minutes."
    exit 1
  fi
fi

rm -f "$STATE_FILE" "$CLI_DIR/.findings.json"
echo "Done. Check: aws inspector2 batch-get-account-status --query 'accounts[0].state.status'"
