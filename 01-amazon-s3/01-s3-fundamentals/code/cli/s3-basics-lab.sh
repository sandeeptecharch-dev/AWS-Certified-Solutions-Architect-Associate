#!/usr/bin/env bash
# Lab 1 (part 1): create ShopFast's shared lab bucket in Mumbai, upload objects with metadata,
# list prefixes, read metadata, try a conditional write and a multipart upload.
# The bucket name is saved in .lab41.env; labs in 4.1.2-4.1.6 reuse it.
# 💰 Cost: a few cents at most (a 40 MB test file, a handful of requests). Run ./cleanup.sh after the labs.
set -euo pipefail

REGION="${AWS_REGION:-ap-south-1}"
HERE="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="$HERE/.lab41.env"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

if [ -f "$ENV_FILE" ]; then
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  echo "Reusing bucket $BUCKET from .lab41.env"
else
  # Global namespace name: account ID + 4 random chars keeps it unique worldwide.
  SUFFIX=$(LC_ALL=C tr -dc 'a-z0-9' </dev/urandom | head -c 4 || true)
  BUCKET="shopfast-lab41-${ACCOUNT_ID}-${SUFFIX}"
  echo "1/7 Create bucket $BUCKET in $REGION"
  aws s3api create-bucket --bucket "$BUCKET" --region "$REGION" \
    --create-bucket-configuration "LocationConstraint=$REGION" --output text >/dev/null
  aws s3api wait bucket-exists --bucket "$BUCKET"
  echo "BUCKET=$BUCKET" > "$ENV_FILE"
  echo "REGION=$REGION" >> "$ENV_FILE"
fi

echo "2/7 Tag the bucket and turn on versioning (needed by later labs)"
aws s3api put-bucket-tagging --bucket "$BUCKET" \
  --tagging 'TagSet=[{Key=Project,Value=shopfast-lab41},{Key=Environment,Value=lab},{Key=Owner,Value=student}]'
aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled

echo "3/7 Check the secure defaults AWS applied"
aws s3api get-public-access-block --bucket "$BUCKET" --query PublicAccessBlockConfiguration --output table
aws s3api get-bucket-ownership-controls --bucket "$BUCKET" --query 'OwnershipControls.Rules[0].ObjectOwnership' --output text
aws s3api get-bucket-encryption --bucket "$BUCKET" \
  --query 'ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm' --output text

echo "4/7 Upload 3 'product images' with content type, cache header and user metadata"
for id in 1042 1043 2001; do
  head -c 2048 /dev/urandom > "$WORK/front-800.webp"
  aws s3 cp "$WORK/front-800.webp" "s3://$BUCKET/images/products/$id/front-800.webp" \
    --content-type image/webp --cache-control "max-age=31536000" \
    --metadata "seller-id=S-$id" --only-show-errors
done
aws s3api list-objects-v2 --bucket "$BUCKET" --prefix images/products/ --delimiter / \
  --query 'CommonPrefixes[].Prefix' --output text

echo "5/7 Read metadata without downloading"
aws s3api head-object --bucket "$BUCKET" --key images/products/1042/front-800.webp \
  --query '{Size:ContentLength,Type:ContentType,Cache:CacheControl,Meta:Metadata,Enc:ServerSideEncryption}' --output json

echo "6/7 Conditional write: create-only-if-absent (second try must fail with PreconditionFailed)"
echo "order_id,total_inr" > "$WORK/orders.csv"
aws s3api put-object --bucket "$BUCKET" --key exports/orders-2026-12-20.csv --body "$WORK/orders.csv" \
  --if-none-match '*' --query ETag --output text
if aws s3api put-object --bucket "$BUCKET" --key exports/orders-2026-12-20.csv --body "$WORK/orders.csv" \
     --if-none-match '*' >/dev/null 2>"$WORK/err"; then
  echo "    unexpected: overwrite worked"
else
  echo "    blocked as expected: $(grep -o 'PreconditionFailed' "$WORK/err" | head -1)"
fi

echo "7/7 Multipart upload: a 40 MB file with 8 MB parts (the CLI splits it for you)"
head -c $((40 * 1024 * 1024)) /dev/urandom > "$WORK/catalog-video.mp4"
aws configure set default.s3.multipart_chunksize 8MB
aws s3 cp "$WORK/catalog-video.mp4" "s3://$BUCKET/videos/catalog-video.mp4" --only-show-errors
aws s3api head-object --bucket "$BUCKET" --key videos/catalog-video.mp4 --query '{Size:ContentLength,ETag:ETag}' --output json
echo "    An ETag ending in -5 means 5 parts (40 MB / 8 MB). It is NOT an MD5 of the file."

echo
echo "Bucket: $BUCKET   (saved in $ENV_FILE)"
echo "Next: Lab 1 part 2 in 4.1.2 (lifecycle). Cleanup at the end: ./cleanup.sh"
