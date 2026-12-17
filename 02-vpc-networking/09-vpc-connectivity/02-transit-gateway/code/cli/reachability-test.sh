#!/usr/bin/env bash
# Lab 2: prove segmentation with Reachability Analyzer. 💰 $0.10 per analysis (3 analyses = $0.30).
#   prod -> shared : expect True      dev -> shared : expect True      dev -> prod : expect False
set -euo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
# shellcheck disable=SC1090
source "$(dirname "$0")/.lab292.env"
TAG="ResourceType=network-insights-path,Tags=[{Key=Project,Value=shopfast-lab292}]"

analyse() {
  local path analysis status found
  path=$(aws ec2 create-network-insights-path --source "$2" --destination "$3" --protocol tcp --destination-port 443 \
    --tag-specifications "$TAG" --query 'NetworkInsightsPath.NetworkInsightsPathId' --output text)
  analysis=$(aws ec2 start-network-insights-analysis --network-insights-path-id "$path" \
    --query 'NetworkInsightsAnalysis.NetworkInsightsAnalysisId' --output text)
  for _ in $(seq 1 30); do
    status=$(aws ec2 describe-network-insights-analyses --network-insights-analysis-ids "$analysis" --query 'NetworkInsightsAnalyses[0].Status' --output text)
    [[ "$status" != "running" ]] && break; sleep 5
  done
  found=$(aws ec2 describe-network-insights-analyses --network-insights-analysis-ids "$analysis" --query 'NetworkInsightsAnalyses[0].NetworkPathFound' --output text)
  echo "$1: NetworkPathFound=$found"
  [[ "$found" == "False" ]] && aws ec2 describe-network-insights-analyses --network-insights-analysis-ids "$analysis" \
    --query 'NetworkInsightsAnalyses[0].Explanations[0].ExplanationCode' --output text | sed 's/^/   why: /'
  return 0
}
analyse "prod -> shared" "$ENI_prod" "$ENI_shared"
analyse "dev  -> shared" "$ENI_dev"  "$ENI_shared"
analyse "dev  -> prod  " "$ENI_dev"  "$ENI_prod"
