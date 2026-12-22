#!/usr/bin/env bash
# 🧹 Disable and delete the lab distribution (CloudFront needs it disabled first: ~15 min),
# delete the OAC, empty and delete the site bucket.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${LAB_ENV:-$HERE/../../../01-s3-fundamentals/code/cli/.lab41.env}"
[ -f "$ENV_FILE" ] || { echo "No .lab41.env, nothing to clean."; exit 0; }
# shellcheck disable=SC1090
source "$ENV_FILE"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [ -n "${DIST_ID:-}" ]; then
  echo "Disabling distribution $DIST_ID"
  ETAG=$(aws cloudfront get-distribution-config --id "$DIST_ID" --query ETag --output text)
  aws cloudfront get-distribution-config --id "$DIST_ID" --query DistributionConfig --output json |
    python3 -c 'import json,sys; c=json.load(sys.stdin); c["Enabled"]=False; print(json.dumps(c))' > "$WORK/cfg.json"
  aws cloudfront update-distribution --id "$DIST_ID" --if-match "$ETAG" --distribution-config "file://$WORK/cfg.json" >/dev/null
  echo "Waiting until disabled (up to ~15 minutes)…"
  aws cloudfront wait distribution-deployed --id "$DIST_ID"
  ETAG=$(aws cloudfront get-distribution --id "$DIST_ID" --query ETag --output text)
  aws cloudfront delete-distribution --id "$DIST_ID" --if-match "$ETAG"
  echo "Deleted distribution"
fi
if [ -n "${OAC_ID:-}" ]; then
  ETAG=$(aws cloudfront get-origin-access-control --id "$OAC_ID" --query ETag --output text)
  aws cloudfront delete-origin-access-control --id "$OAC_ID" --if-match "$ETAG" && echo "Deleted OAC"
fi
if [ -n "${SITE_BUCKET:-}" ]; then
  aws s3 rm "s3://$SITE_BUCKET" --recursive --only-show-errors
  aws s3api delete-bucket --bucket "$SITE_BUCKET" && echo "Deleted $SITE_BUCKET"
fi
sed -i.bak -e '/^SITE_BUCKET=/d' -e '/^OAC_ID=/d' -e '/^DIST_ID=/d' -e '/^DIST_DOMAIN=/d' "$ENV_FILE" && rm -f "$ENV_FILE.bak"
echo "Done."
