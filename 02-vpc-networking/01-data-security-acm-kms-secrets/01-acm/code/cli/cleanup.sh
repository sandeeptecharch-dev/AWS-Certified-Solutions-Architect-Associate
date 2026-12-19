#!/usr/bin/env bash
# 🧹 Delete the lab certificates listed in .lab-acm.env (does not touch anything else).
# A certificate attached to a load balancer or CloudFront can't be deleted: detach it first.
set -euo pipefail
REGION="${AWS_REGION:-ap-south-1}"
[ -f .lab-acm.env ] || { echo "No .lab-acm.env here, nothing to clean."; exit 0; }
# shellcheck disable=SC1091
source .lab-acm.env
for ARN in "${CERT_ARN:-}" "${PUBLIC_CERT_ARN:-}"; do
  [ -n "$ARN" ] || continue
  echo "Deleting $ARN"
  aws acm delete-certificate --region "$REGION" --certificate-arn "$ARN" || echo "  (already gone or still in use)"
done
rm -f .lab-acm.env
echo "Done. If you added a validation CNAME for the public cert, you may delete it now (lab only!)."
