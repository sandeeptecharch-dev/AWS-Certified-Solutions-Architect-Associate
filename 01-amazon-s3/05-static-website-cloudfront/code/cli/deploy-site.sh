#!/usr/bin/env bash
# Safe deploy of a static site: hashed assets first (cache 1 year), then other files,
# then index.html LAST (no-cache), then invalidate only /index.html.
# Usage: ./deploy-site.sh <build-folder>     (SITE_BUCKET and DIST_ID from env vars or .lab41.env)
# 💰 Free inside the S3/CloudFront free tiers; 1,000 invalidation paths/month free.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="${1:?usage: deploy-site.sh <build-folder>}"
ENV_FILE="${LAB_ENV:-$HERE/../../../01-s3-fundamentals/code/cli/.lab41.env}"
# SITE_BUCKET / DIST_ID can come from the environment (e.g. Terraform outputs) or from .lab41.env
if [ -z "${SITE_BUCKET:-}" ] && [ -f "$ENV_FILE" ]; then
  # shellcheck disable=SC1090
  source "$ENV_FILE"
fi
: "${SITE_BUCKET:?set SITE_BUCKET (and DIST_ID) or run website-lab.sh first}"

echo "  a) hashed assets → cache forever"
aws s3 sync "$SRC/assets" "s3://$SITE_BUCKET/assets" \
  --cache-control "public, max-age=31536000, immutable" --only-show-errors
echo "  b) other files (404.html, robots.txt…) → 5 minutes"
aws s3 sync "$SRC" "s3://$SITE_BUCKET" --exclude "assets/*" --exclude "index.html" \
  --cache-control "public, max-age=300" --only-show-errors
echo "  c) index.html LAST → no-cache"
aws s3 cp "$SRC/index.html" "s3://$SITE_BUCKET/index.html" \
  --cache-control "no-cache" --content-type "text/html; charset=utf-8" --only-show-errors
if [ -n "${DIST_ID:-}" ]; then
  echo "  d) invalidate /index.html only"
  aws cloudfront create-invalidation --distribution-id "$DIST_ID" --paths /index.html \
    --query 'Invalidation.{Id:Id,Status:Status}' --output text
fi
echo "  deployed $SRC → s3://$SITE_BUCKET"
