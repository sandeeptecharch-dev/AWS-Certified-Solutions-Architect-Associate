#!/usr/bin/env bash
# Lab 3 (2.7): generate traffic that Flow Logs will record as ACCEPT and REJECT.
#   laptop -> web:80              ACCEPT (sg-web allows your IP)
#   laptop -> web:22, 3389, 5432  REJECT (a mini "port scan": not in sg-web)
#   web    -> db:5432             ACCEPT (sg-db allows sg-web)
#   web    -> db:6379             REJECT (not in sg-db)
# FREE (a few KB of traffic).
set -uo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$DIR/../../../01-security-groups/code/cli/.lab27.env"
# shellcheck source=/dev/null
source "$STATE_FILE"
export AWS_REGION

echo "laptop -> web:80 (5 requests)"
for _ in 1 2 3 4 5; do curl -s -m 5 -o /dev/null -w "  HTTP %{http_code}\n" "http://$WEB_PUBLIC_IP/"; done

echo "laptop -> web:22, 3389, 5432 (each should time out after 3 s)"
for port in 22 3389 5432; do
  if timeout 3 bash -c "echo > /dev/tcp/$WEB_PUBLIC_IP/$port" 2>/dev/null; then
    echo "  port $port OPEN (unexpected!)"
  else
    echo "  port $port timed out (dropped by sg-web)"
  fi
done

echo "web -> db (via SSM)"
"$DIR/../../../01-security-groups/code/cli/test-from-web.sh" 5432
"$DIR/../../../01-security-groups/code/cli/test-from-web.sh" 6379
echo
echo "Done at $(date '+%H:%M:%S'). Records reach CloudWatch Logs in about 5 minutes; then run ./run-insights.sh"
