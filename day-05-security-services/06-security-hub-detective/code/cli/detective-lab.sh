#!/usr/bin/env bash
# Lab 3 (11.6): Amazon Detective.
#   I_ACCEPT_DETECTIVE_COST=yes ./detective-lab.sh enable      create the behavior graph
#   ./detective-lab.sh investigate <IAM_ROLE_OR_USER_ARN>      investigate the last 24 hours and print a report
# 💰 COST: free for the first 30 days per account and Region. After that $2.50 per GB analyzed in
#    Mumbai, every day, until you run ./cleanup.sh. Turning Detective off does not pause the 30 days.
set -euo pipefail

export AWS_REGION="${AWS_REGION:-ap-south-1}"
export AWS_DEFAULT_REGION="$AWS_REGION" # AWS CLI v1 only reads this one
CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab116.env"
ACTION="${1:-help}"

[ "$ACTION" = "help" ] && { sed -n '2,6p' "$0"; exit 0; }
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

GRAPH_ARN="$(aws detective list-graphs --query 'GraphList[0].Arn' --output text)"

case "$ACTION" in
  enable)
    if [ "$GRAPH_ARN" != "None" ]; then
      echo "Detective is already on: $GRAPH_ARN"
      echo "The lab will reuse it. Cleanup only deletes a graph that this lab created."
      exit 0
    fi
    if [ "${I_ACCEPT_DETECTIVE_COST:-}" != "yes" ]; then
      echo "Detective bills per GB after its 30-day trial. To continue:"
      echo "  I_ACCEPT_DETECTIVE_COST=yes ./detective-lab.sh enable"
      exit 1
    fi
    GRAPH_ARN="$(aws detective create-graph --tags Project=shopfast-lab116 --query GraphArn --output text)"
    {
      echo "GRAPH_CREATED=$GRAPH_ARN"
      [ -n "${LAB_REGION:-}" ] || echo "LAB_REGION=$AWS_REGION"
      [ -n "${LAB_ACCOUNT:-}" ] || echo "LAB_ACCOUNT=$ACCOUNT_ID"
    } >> "$STATE_FILE"
    echo "Created $GRAPH_ARN"
    aws detective list-datasource-packages --graph-arn "$GRAPH_ARN"
    echo "Give it time: a new graph has little data, and baselines need about 2 weeks."
    ;;
  investigate)
    ENTITY="${2:?Give the ARN of an IAM role or user}"
    [ "$GRAPH_ARN" != "None" ] || { echo "Run the enable step first."; exit 1; }
    START="$(python3 -c 'import datetime as d; print((d.datetime.now(d.timezone.utc)-d.timedelta(hours=24)).strftime("%Y-%m-%dT%H:%M:%SZ"))')"
    END="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    ID="$(aws detective start-investigation --graph-arn "$GRAPH_ARN" --entity-arn "$ENTITY" \
      --scope-start-time "$START" --scope-end-time "$END" --query InvestigationId --output text)"
    echo "Investigation $ID is running"
    STATUS="RUNNING"
    for _ in $(seq 1 40); do
      STATUS="$(aws detective get-investigation --graph-arn "$GRAPH_ARN" --investigation-id "$ID" --query Status --output text)"
      [ "$STATUS" = "RUNNING" ] || break
      sleep 15
    done
    echo "Status: $STATUS"
    [ "$STATUS" = "SUCCESSFUL" ] || { echo "Not finished. Look in the console: Detective > Investigations."; exit 1; }
    echo "Report command (needs: pip install boto3):"
    echo "  python3 detective_report.py --graph-arn $GRAPH_ARN --investigation-id $ID"
    python3 "$CLI_DIR/detective_report.py" --graph-arn "$GRAPH_ARN" --investigation-id "$ID"
    ;;
  *) sed -n '2,6p' "$0"; exit 1 ;;
esac
