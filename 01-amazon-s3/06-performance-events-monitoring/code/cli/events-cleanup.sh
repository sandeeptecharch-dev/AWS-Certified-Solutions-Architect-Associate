#!/usr/bin/env bash
# 🧹 Remove the bucket notification (incl. EventBridge flag), request metrics config and the SQS queue.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${LAB_ENV:-$HERE/../../../01-s3-fundamentals/code/cli/.lab41.env}"
[ -f "$ENV_FILE" ] || { echo "No .lab41.env, nothing to clean."; exit 0; }
# shellcheck disable=SC1090
source "$ENV_FILE"
REGION="${REGION:-ap-south-1}"
aws s3api put-bucket-notification-configuration --bucket "$BUCKET" --notification-configuration '{}'
aws s3api delete-bucket-metrics-configuration --bucket "$BUCKET" --id uploads 2>/dev/null || true
if [ -n "${QUEUE_URL:-}" ]; then
  aws sqs delete-queue --region "$REGION" --queue-url "$QUEUE_URL" && echo "Deleted queue"
fi
sed -i.bak '/^QUEUE_URL=/d' "$ENV_FILE" && rm -f "$ENV_FILE.bak"
echo "Done."
