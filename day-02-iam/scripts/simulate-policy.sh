#!/usr/bin/env bash
# Day 2 - Dry-run a policy: would these actions be allowed or denied?
# City analogy: test a keycard on every door BEFORE you print it.
# Nothing is created or attached. Free.
#
# Usage:
#   bash simulate-policy.sh <policy.json> [more-policy.json ...] -- <action> [action ...]
# Optional environment variables:
#   RESOURCE=<arn>       resource to test against (default: *)
#   BOUNDARY=<file.json> also apply a permission boundary
#
# Examples (run from the day-02-iam folder):
#   bash scripts/simulate-policy.sh policies/s3-read-one-bucket.json -- s3:GetObject s3:PutObject
#   RESOURCE=arn:aws:s3:::city-library/map.pdf \
#     bash scripts/simulate-policy.sh policies/s3-full-access-one-bucket.json policies/explicit-deny-delete.json \
#     -- s3:GetObject s3:DeleteObject
#   BOUNDARY=policies/permission-boundary-trainee.json \
#     bash scripts/simulate-policy.sh policies/admin-everything.json -- s3:ListAllMyBuckets ec2:RunInstances iam:CreateUser
set -euo pipefail

policies=()
while [[ $# -gt 0 && "$1" != "--" ]]; do
  policies+=("file://$1"); shift
done
[[ $# -gt 0 ]] && shift   # drop the --
actions=("$@")

if [[ ${#policies[@]} -eq 0 || ${#actions[@]} -eq 0 ]]; then
  sed -n '2,20p' "$0"; exit 1
fi

args=(--policy-input-list "${policies[@]}" --action-names "${actions[@]}"
      --resource-arns "${RESOURCE:-*}")
if [[ -n "${BOUNDARY:-}" ]]; then
  args+=(--permissions-boundary-policy-input-list "file://${BOUNDARY}")
  echo "Permission boundary: $BOUNDARY"
fi
echo "Policies : ${policies[*]#file://}"
echo "Resource : ${RESOURCE:-*}"
echo

aws iam simulate-custom-policy "${args[@]}" \
  --query "EvaluationResults[].[EvalActionName,EvalDecision]" --output table

echo
echo "allowed        = some Allow matched and nothing denied"
echo "explicitDeny   = a Deny statement matched (always wins)"
echo "implicitDeny   = no Allow matched (or the boundary did not allow it)"
