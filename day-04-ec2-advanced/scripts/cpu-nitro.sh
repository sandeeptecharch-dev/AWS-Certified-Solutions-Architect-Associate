#!/usr/bin/env bash
# Day 4 - Look under the bonnet: hypervisor (Nitro or Xen), vCPUs, cores, threads per core,
# network speed, ENA/EFA support, hibernation support and instance store, for a few car models.
# Usage: bash cpu-nitro.sh                          # a default set of types
#        bash cpu-nitro.sh m7i.xlarge m7g.xlarge c5n.18xlarge
# Free and read-only.
set -euo pipefail
R=${AWS_REGION:-$(aws configure get region || true)}; R=${R:-us-east-1}
TYPES=("$@"); [[ ${#TYPES[@]} -eq 0 ]] && TYPES=(t2.micro t3.micro m7i.xlarge m7g.xlarge m7a.xlarge c7gn.16xlarge m6id.large)
aws ec2 describe-instance-types --region "$R" --instance-types "${TYPES[@]}" --output table \
  --query "sort_by(InstanceTypes,&InstanceType)[].{Type:InstanceType,Hypervisor:Hypervisor,vCPU:VCpuInfo.DefaultVCpus,Cores:VCpuInfo.DefaultCores,ThreadsPerCore:VCpuInfo.DefaultThreadsPerCore,Arch:ProcessorInfo.SupportedArchitectures[0],Network:NetworkInfo.NetworkPerformance,ENA:NetworkInfo.EnaSupport,EFA:NetworkInfo.EfaSupported,Hibernate:HibernationSupported,InstanceStoreGB:InstanceStorageInfo.TotalSizeInGB}"
cat <<'TXT'
Read it like this:
  Hypervisor nitro    = modern chassis. xen = older generation (t2, m4, c4...).
  vCPU = Cores x ThreadsPerCore. Intel m7i: 2 threads per core. Graviton m7g and AMD m7a: 1.
  InstanceStoreGB     = glovebox size (only types with a "d", and the I family).
  Valid core/thread counts for CPU options: VCpuInfo.ValidCores / ValidThreadsPerCore.
TXT
