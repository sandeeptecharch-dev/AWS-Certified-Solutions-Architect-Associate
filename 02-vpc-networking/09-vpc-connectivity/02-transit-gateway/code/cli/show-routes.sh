#!/usr/bin/env bash
# Lab 2: print what each TGW route table has learned (free, read-only).
set -euo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
# shellcheck disable=SC1090
source "$(dirname "$0")/.lab292.env"
for seg in prod nonprod shared; do
  v="TGWRT_$seg"
  echo "== rt-$seg (${!v})"
  aws ec2 search-transit-gateway-routes --transit-gateway-route-table-id "${!v}" \
    --filters Name=state,Values=active,blackhole \
    --query 'Routes[].[DestinationCidrBlock,Type,State]' --output text | sort
done
# Expected:
# == rt-prod      10.0.0.0/16 propagated active | 10.100.0.0/16 propagated active
# == rt-nonprod   10.0.0.0/16 static blackhole  | 10.100.0.0/16 propagated active | 10.2.0.0/16 propagated active
# == rt-shared    10.0.0.0/16, 10.100.0.0/16, 10.2.0.0/16 propagated active
