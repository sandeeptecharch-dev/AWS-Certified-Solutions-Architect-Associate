#!/usr/bin/env bash
# Lab 1: prove the non-transitive rule with VPC Reachability Analyzer.
#   Path 1: payments -> shared  (direct peering)          expected: NetworkPathFound = True
#   Path 2: payments -> prod    (would need transit)      expected: NetworkPathFound = False
# 💰 Each analysis costs $0.10 (2 analyses = $0.20). Run ./reachability-test.sh fix to test again after
#    you add a direct prod <-> payments peering (one more analysis).
set -euo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
STATE_FILE="$(dirname "$0")/.lab291.env"
# shellcheck disable=SC1090
source "$STATE_FILE"
TAG="ResourceType=network-insights-path,Tags=[{Key=Project,Value=shopfast-lab291}]"

analyse() {  # analyse <label> <src-eni> <dst-eni>
  local path analysis found
  path=$(aws ec2 create-network-insights-path --source "$2" --destination "$3" --protocol tcp \
    --destination-port 443 --tag-specifications "$TAG" --query 'NetworkInsightsPath.NetworkInsightsPathId' --output text)
  analysis=$(aws ec2 start-network-insights-analysis --network-insights-path-id "$path" \
    --query 'NetworkInsightsAnalysis.NetworkInsightsAnalysisId' --output text)
  for _ in $(seq 1 30); do
    status=$(aws ec2 describe-network-insights-analyses --network-insights-analysis-ids "$analysis" \
      --query 'NetworkInsightsAnalyses[0].Status' --output text)
    [[ "$status" != "running" ]] && break
    sleep 5
  done
  found=$(aws ec2 describe-network-insights-analyses --network-insights-analysis-ids "$analysis" \
    --query 'NetworkInsightsAnalyses[0].NetworkPathFound' --output text)
  echo "$1: NetworkPathFound=$found   (analysis $analysis)"
  if [[ "$found" == "False" ]]; then
    aws ec2 describe-network-insights-analyses --network-insights-analysis-ids "$analysis" \
      --query 'NetworkInsightsAnalyses[0].Explanations[0].[ExplanationCode,Direction]' --output text | sed 's/^/   why: /'
  fi
}

if [[ "${1:-}" == "fix" ]]; then
  analyse "payments -> prod (after direct peering)" "$ENI_payments" "$ENI_prod"
else
  analyse "payments -> shared" "$ENI_payments" "$ENI_shared"
  analyse "payments -> prod  " "$ENI_payments" "$ENI_prod"
fi
