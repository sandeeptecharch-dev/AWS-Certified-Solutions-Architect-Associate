#!/usr/bin/env bash
# READ-ONLY: what does Shield see in this account? Free. Creates nothing, subscribes to nothing.
# ⚠️ Never run `aws shield create-subscription` in a lab: it starts a 1-YEAR commitment at $3,000/month.
set -euo pipefail
# The Shield API is global and lives in us-east-1
echo "Shield Advanced subscription (INACTIVE = you only have the free Shield Standard, which is always on):"
aws shield get-subscription-state --region us-east-1 --query SubscriptionState --output text

echo "DDoS events Shield detected on this account's resources in the last year (free for everyone):"
aws shield describe-attack-statistics --region us-east-1 \
  --query '{From:TimeRange.FromInclusive,To:TimeRange.ToExclusive,Items:DataItems}' --output json

echo "Internet-facing load balancers in ${AWS_REGION:-ap-south-1} (each one is an attack surface):"
aws elbv2 describe-load-balancers --region "${AWS_REGION:-ap-south-1}" \
  --query "LoadBalancers[?Scheme=='internet-facing'].[LoadBalancerName,Type,DNSName]" --output table
