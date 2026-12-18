#!/usr/bin/env bash
# Lab 3 (2.7): run three CloudWatch Logs Insights queries on the lab flow logs (last 60 minutes).
# 💰 $0.0067 per GB scanned (Mumbai). This lab's log group is a few MB: fractions of a cent.
# Usage: ./run-insights.sh [rejects|talkers|replies|all]   (default: all)
set -euo pipefail
STATE_FILE="$(cd "$(dirname "$0")/../../../01-security-groups/code/cli" && pwd)/.lab27.env"
# shellcheck source=/dev/null
source "$STATE_FILE"
export AWS_REGION
LOG_GROUP=/shopfast/lab27/vpc-flow

# Custom format = 24 space-separated fields (see enable-flow-logs.sh). parse names them.
PARSE='parse @message "* * * * * * * * * * * * * * * * * * * * * * * *" as ver, acct, eni, src, dst, sport, dport, proto, pkts, bytes, fstart, fend, action, status, vpc, subnet, instance, flags, pktsrc, pktdst, az, dir, path, awssvc'

declare -A Q
Q[rejects]="$PARSE | filter action = \"REJECT\" | stats count(*) as rejects by src, dst, dport, dir | sort rejects desc | limit 20"
Q[talkers]="$PARSE | filter action = \"ACCEPT\" | stats sum(bytes) as total_bytes, count(*) as flows by pktsrc, pktdst, dport | sort total_bytes desc | limit 10"
Q[replies]="$PARSE | filter dir = \"egress\" and action = \"REJECT\" | stats count(*) as dropped_replies by eni, src, sport, dst | limit 20"

run() {
  local name=$1 id status
  echo "=== $name ==="
  id=$(aws logs start-query --log-group-name "$LOG_GROUP" --start-time "$(( $(date +%s) - 3600 ))" \
    --end-time "$(date +%s)" --query-string "${Q[$name]}" --query queryId --output text)
  for _ in $(seq 1 30); do
    status=$(aws logs get-query-results --query-id "$id" --query status --output text)
    [[ "$status" == "Complete" || "$status" == "Failed" || "$status" == "Cancelled" ]] && break
    sleep 2
  done
  # shellcheck disable=SC2016  # backticks are JMESPath literals, not shell
  aws logs get-query-results --query-id "$id" --output text \
    --query 'results[*].join(`"  "`, map(&join(`"="`, [field, value]), @[?field!=`"@ptr"`]))'
  echo
}

case "${1:-all}" in
  all) for q in rejects talkers replies; do run "$q"; done ;;
  rejects|talkers|replies) run "$1" ;;
  *) echo "usage: $0 [rejects|talkers|replies|all]"; exit 1 ;;
esac
# Expected (rejects), roughly:
#   src=<your IP>  dst=10.0.0.x  dport=22    dir=ingress  rejects=1..3
#   src=<your IP>  dst=10.0.0.x  dport=3389  dir=ingress  rejects=1..3
#   src=10.0.0.x   dst=10.0.64.10 dport=6379 dir=ingress  rejects=1..3   <- recorded on the DB's ENI
# "replies" is empty unless a NACL drops return traffic (try it with ../../02-network-acls/code/cli/nacl-lab.sh broken)
