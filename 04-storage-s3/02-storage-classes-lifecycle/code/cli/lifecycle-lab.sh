#!/usr/bin/env bash
# Lab 1 (part 2): put objects into different storage classes, apply ShopFast's lifecycle rules,
# and read them back. Needs the lab bucket from 4.1.1 (s3-basics-lab.sh).
# 💰 Cost: rules are free; a few tiny uploads (< $0.01). Objects < 128 KB in IA are billed as 128 KB.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${LAB_ENV:-$HERE/../../../01-s3-fundamentals/code/cli/.lab41.env}"
[ -f "$ENV_FILE" ] || { echo "Run 01-s3-fundamentals/code/cli/s3-basics-lab.sh first."; exit 1; }
# shellcheck disable=SC1090
source "$ENV_FILE"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "1/4 Upload sample data into 3 classes"
head -c 300000 /dev/urandom > "$WORK/invoice-1042.pdf"        # 300 KB: fine for IA
head -c 4096 /dev/urandom > "$WORK/thumb-1042.webp"           # 4 KB: billed as 128 KB in IA!
gzip -c /etc/hosts > "$WORK/alb.log.gz"
aws s3 cp "$WORK/invoice-1042.pdf" "s3://$BUCKET/invoices/2026/12/invoice-1042.pdf" --storage-class STANDARD_IA --only-show-errors
aws s3 cp "$WORK/thumb-1042.webp" "s3://$BUCKET/images/thumbs/1042.webp" --storage-class STANDARD_IA --only-show-errors
aws s3 cp "$WORK/alb.log.gz" "s3://$BUCKET/logs/2026/12/20/alb.log.gz" --storage-class GLACIER_IR --only-show-errors

echo "2/4 Storage class of each object"
aws s3api list-objects-v2 --bucket "$BUCKET" --query 'Contents[].[Key,StorageClass,Size]' --output table

echo "3/4 Apply lifecycle.json (4 rules)"
aws s3api put-bucket-lifecycle-configuration --bucket "$BUCKET" --lifecycle-configuration "file://$HERE/lifecycle.json"
aws s3api get-bucket-lifecycle-configuration --bucket "$BUCKET" \
  --query 'Rules[].{ID:ID,Status:Status,Prefix:Filter.Prefix}' --output table

echo "4/4 Price ShopFast's real log volume offline"
python3 "$HERE/s3_cost_calc.py" --gb 2000 --objects 4000000 --reads-gb 20 --months 12
echo
echo "Question for you: why is the 4 KB thumbnail in STANDARD_IA a bad idea? (answer in solutions.md)"
