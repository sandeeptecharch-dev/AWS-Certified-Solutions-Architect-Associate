#!/usr/bin/env bash
# 🧹 Remove the lab alias and schedule the lab key for deletion after 7 days (the minimum).
# No charge while the key is pending deletion. To undo within 7 days:
#   aws kms cancel-key-deletion --key-id <KEY_ID> && aws kms enable-key --key-id <KEY_ID>
set -euo pipefail
REGION="${AWS_REGION:-ap-south-1}"
[ -f .lab-kms.env ] || { echo "No .lab-kms.env here, nothing to clean."; exit 0; }
# shellcheck disable=SC1091
source .lab-kms.env
aws kms delete-alias --region "$REGION" --alias-name alias/shopfast-lab111 2>/dev/null || true
aws kms schedule-key-deletion --region "$REGION" --key-id "$KEY_ID" --pending-window-in-days 7 \
  --query '{KeyId:KeyId,State:KeyState,DeletionDate:DeletionDate}' --output table
rm -f .lab-kms.env coupons.enc ./*.enc.json
echo "Done. Anything still encrypted with this key becomes unreadable after the deletion date."
