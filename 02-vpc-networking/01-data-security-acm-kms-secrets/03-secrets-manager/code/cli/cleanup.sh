#!/usr/bin/env bash
# 🧹 Delete the lab secret. Lab only: 7-day recovery window (the minimum), so billing stops now
# and you can still restore it for 7 days with: aws secretsmanager restore-secret --secret-id lab/orders/aurora
set -euo pipefail
REGION="${AWS_REGION:-ap-south-1}"
[ -f .lab-secrets.env ] || { echo "No .lab-secrets.env here, nothing to clean."; exit 0; }
aws secretsmanager delete-secret --region "$REGION" --secret-id lab/orders/aurora \
  --recovery-window-in-days 7 --query '{Name:Name,DeletionDate:DeletionDate}' --output table
rm -f .lab-secrets.env
echo "Done. Run the KMS cleanup (02-kms/code/cli/cleanup.sh) too if you used alias/shopfast-lab111."
