#!/usr/bin/env bash
# Day 3 - Compare car models (instance types) side by side.
# City analogy: the brochure at the rental desk: seats (vCPU), boot space (memory),
# engine type (x86 or ARM/Graviton), and whether it is free-tier eligible.
#
# Usage:
#   bash instance-types.sh                         # a starter set across families
#   bash instance-types.sh m7i.large m7g.large     # your own list
#   bash instance-types.sh --free-tier             # every free-tier eligible type here
# Needs: AWS CLI v2, ec2:DescribeInstanceTypes. Free, read-only.
set -euo pipefail

Q='sort_by(InstanceTypes,&InstanceType)[].[InstanceType,VCpuInfo.DefaultVCpus,to_string(MemoryInfo.SizeInMiB),join(`,`,ProcessorInfo.SupportedArchitectures),to_string(BurstablePerformanceSupported),to_string(FreeTierEligible),NetworkInfo.NetworkPerformance]'

if [[ "${1:-}" == "--free-tier" ]]; then
  aws ec2 describe-instance-types --filters Name=free-tier-eligible,Values=true \
    --query "$Q" --output text
else
  TYPES=("$@")
  [[ ${#TYPES[@]} -eq 0 ]] && TYPES=(t3.micro t4g.micro m7i.large m7g.large c7i.large r7i.large i4i.large)
  aws ec2 describe-instance-types --instance-types "${TYPES[@]}" --query "$Q" --output text
fi | awk 'BEGIN{printf "%-14s %5s %9s %-8s %-6s %-6s %s\n","TYPE","vCPU","MEM(GiB)","ARCH","BURST","FREE","NETWORK"}
          {printf "%-14s %5s %9.1f %-8s %-6s %-6s %s %s %s %s\n",$1,$2,$3/1024,$4,$5,$6,$7,$8,$9,$10}'
