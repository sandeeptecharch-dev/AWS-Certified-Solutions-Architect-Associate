#!/usr/bin/env bash
# Lab 2 (part 2): the Diwali incident, safely. Overwrite a file, "rm --recursive" a prefix,
# then undo everything with undelete.py. Needs the lab bucket (versioning on) from 4.1.1.
# 💰 Cost: free (a few small objects and requests).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${LAB_ENV:-$HERE/../../../01-s3-fundamentals/code/cli/.lab41.env}"
[ -f "$ENV_FILE" ] || { echo "Run 01-s3-fundamentals/code/cli/s3-basics-lab.sh first."; exit 1; }
# shellcheck disable=SC1090
source "$ENV_FILE"
REGION="${REGION:-ap-south-1}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "1/6 Versioning status (must be Enabled)"
aws s3api get-bucket-versioning --bucket "$BUCKET" --query Status --output text

echo "2/6 Upload price.json twice (v1: 499, v2: 4999 = a typo that broke checkout)"
echo '{"sku":"TSHIRT-1042","price_inr":499}' > "$WORK/price.json"
aws s3 cp "$WORK/price.json" "s3://$BUCKET/config/price.json" --only-show-errors
echo '{"sku":"TSHIRT-1042","price_inr":4999}' > "$WORK/price.json"
aws s3 cp "$WORK/price.json" "s3://$BUCKET/config/price.json" --only-show-errors
aws s3api list-object-versions --bucket "$BUCKET" --prefix config/price.json \
  --query 'Versions[].[VersionId,IsLatest,Size]' --output table

echo "3/6 Roll back: copy the OLDEST version on top (it becomes v3 = current)"
OLD=$(aws s3api list-object-versions --bucket "$BUCKET" --prefix config/price.json \
  --query 'sort_by(Versions,&LastModified)[0].VersionId' --output text)
aws s3api copy-object --bucket "$BUCKET" --key config/price.json \
  --copy-source "$BUCKET/config/price.json?versionId=$OLD" --query VersionId --output text
aws s3 cp "s3://$BUCKET/config/price.json" - ; echo

echo "4/6 The incident: delete every product image"
aws s3 rm "s3://$BUCKET/images/products/" --recursive
echo "    Objects left under images/products/: $(aws s3api list-objects-v2 --bucket "$BUCKET" --prefix images/products/ --query 'KeyCount' --output text)"

echo "5/6 What S3 really did: delete markers"
aws s3api list-object-versions --bucket "$BUCKET" --prefix images/products/ \
  --query 'DeleteMarkers[].[Key,IsLatest]' --output table

echo "6/6 Undo: dry run first, then for real"
python3 "$HERE/undelete.py" --bucket "$BUCKET" --prefix images/products/ --region "$REGION"
python3 "$HERE/undelete.py" --bucket "$BUCKET" --prefix images/products/ --region "$REGION" --apply
echo "    Objects back under images/products/: $(aws s3api list-objects-v2 --bucket "$BUCKET" --prefix images/products/ --query 'KeyCount' --output text)"
