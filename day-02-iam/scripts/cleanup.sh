#!/usr/bin/env bash
# Day 2 - Remove what the labs created. Keeps your Lab 1 admin user.
# City analogy: hand the visitor badge back and shred the guest list.
# Usage: bash cleanup.sh
set -euo pipefail

ROLE=${ROLE:-CityVisitorRole}

if aws iam get-role --role-name "$ROLE" >/dev/null 2>&1; then
  for arn in $(aws iam list-attached-role-policies --role-name "$ROLE" \
                 --query "AttachedPolicies[].PolicyArn" --output text); do
    echo "Detaching $arn"
    aws iam detach-role-policy --role-name "$ROLE" --policy-arn "$arn"
  done
  for name in $(aws iam list-role-policies --role-name "$ROLE" \
                  --query "PolicyNames[]" --output text); do
    echo "Deleting inline policy $name"
    aws iam delete-role-policy --role-name "$ROLE" --policy-name "$name"
  done
  aws iam delete-role --role-name "$ROLE"
  echo "Deleted role $ROLE"
else
  echo "Role $ROLE not found, nothing to do."
fi
