#!/usr/bin/env bash
# Run network tests ON the web server with SSM Run Command (no SSH).
# Usage: ./test-from-web.sh [port]       default port 5432 (the fake DB). Try 6379 to see a blocked port.
# FREE: SSM Run Command has no charge for this use.
set -euo pipefail
STATE_FILE="$(cd "$(dirname "$0")" && pwd)/.lab27.env"
# shellcheck source=/dev/null
source "$STATE_FILE"
export AWS_REGION
PORT="${1:-5432}"

echo "Waiting for web ($INST_WEB) to be Online in SSM..."
for _ in $(seq 1 30); do
  PING=$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$INST_WEB" \
    --query 'InstanceInformationList[0].PingStatus' --output text 2>/dev/null || true)
  [[ "$PING" == "Online" ]] && break
  sleep 10
done
[[ "${PING:-}" == "Online" ]] || { echo "❌ web is not Online in SSM (route to IGW? NACL blocking 443 or ephemeral ports?)"; exit 1; }

CMD="curl -s -m 5 http://${DB_IP}:${PORT}/ || echo TIMEOUT: no answer from ${DB_IP}:${PORT} within 5 s"
CMD_ID=$(aws ssm send-command --instance-ids "$INST_WEB" --document-name AWS-RunShellScript \
  --comment "lab 2.7 web to db:${PORT}" --parameters "{\"commands\":[\"$CMD\"]}" \
  --query Command.CommandId --output text)
sleep 5
aws ssm wait command-executed --command-id "$CMD_ID" --instance-id "$INST_WEB" 2>/dev/null || true
echo "web -> ${DB_IP}:${PORT}:"
aws ssm get-command-invocation --command-id "$CMD_ID" --instance-id "$INST_WEB" \
  --query StandardOutputContent --output text
# Expected:
#   port 5432, sg-db allows sg-web  -> "fake orders DB answering on 5432 (lab 2.7)"
#   port 6379 (not in sg-db)        -> "TIMEOUT: no answer from 10.0.64.10:6379 within 5 s"
#   after removing the sg-web rule  -> TIMEOUT on 5432 too
