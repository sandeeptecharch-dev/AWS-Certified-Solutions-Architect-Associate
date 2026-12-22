#!/usr/bin/env bash
# Day 2 - Who am I right now? Root, an IAM user, or someone wearing a role badge?
# City analogy: look at the ID card hanging around your neck.
# Usage: bash whoami.sh
# Needs: AWS CLI v2 with credentials (AWS CloudShell works out of the box)
set -euo pipefail

arn=$(aws sts get-caller-identity --query Arn --output text)
account=$(aws sts get-caller-identity --query Account --output text)

echo "Account : $account"
echo "ARN     : $arn"
echo

case "$arn" in
  *":root")
    echo "You are the ROOT user (the master key)."
    echo "Lock it away: create an admin user in Lab 1 and sign in with that instead." ;;
  *":user/"*)
    echo "You are the IAM USER '${arn##*/}' (a personal ID card)."
    echo "Groups you belong to:"
    aws iam list-groups-for-user --user-name "${arn##*/}" \
      --query "Groups[].GroupName" --output text | tr '\t' '\n' | sed 's/^/  - /' ;;
  *":assumed-role/"*)
    rest=${arn#*:assumed-role/}
    echo "You are wearing the ROLE '${rest%%/*}' (a visitor badge)."
    echo "Session name: ${rest#*/}  (temporary credentials from STS)" ;;
  *)
    echo "Some other identity type (federated user, etc.)." ;;
esac
