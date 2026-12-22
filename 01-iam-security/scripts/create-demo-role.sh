#!/usr/bin/env bash
# Day 2 - Create a "visitor badge" role you can assume from your own account.
# City analogy: the front desk prints a badge (role) with a guest list (trust policy),
# floors it opens (ReadOnlyAccess) and one door it keeps shut (explicit deny).
#
# Usage (from the day-02-iam folder): bash scripts/create-demo-role.sh
# Needs: signed in as an IAM admin user (NOT root - root cannot assume roles).
# Cost: free. Remove with: bash scripts/cleanup.sh
set -euo pipefail

ROLE=${ROLE:-CityVisitorRole}
HERE=$(cd "$(dirname "$0")/.." && pwd)
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

trust=$(sed "s/ACCOUNT_ID/${ACCOUNT_ID}/" "$HERE/policies/trust-same-account.json")

if aws iam get-role --role-name "$ROLE" >/dev/null 2>&1; then
  echo "Role $ROLE already exists, reusing it."
else
  echo "1) Creating role $ROLE with a trust policy for account $ACCOUNT_ID"
  aws iam create-role --role-name "$ROLE" \
    --assume-role-policy-document "$trust" \
    --max-session-duration 3600 \
    --description "Day 2 IAM lab: visitor badge" >/dev/null
fi

echo "2) Attaching AWS managed policy ReadOnlyAccess (opens every 'look' door)"
aws iam attach-role-policy --role-name "$ROLE" \
  --policy-arn arn:aws:iam::aws:policy/ReadOnlyAccess

echo "3) Adding inline explicit Deny on ec2:DescribeInstances (one door kept shut)"
aws iam put-role-policy --role-name "$ROLE" --policy-name KeepThisDoorShut \
  --policy-document "file://$HERE/policies/deny-ec2-describe-instances.json"

echo
echo "Done. Role ARN:"
aws iam get-role --role-name "$ROLE" --query Role.Arn --output text
echo
echo "Next: python3 scripts/assume_role_demo.py $ROLE"
echo "(IAM is eventually consistent: if the first try says AccessDenied, wait 10 seconds and retry.)"
