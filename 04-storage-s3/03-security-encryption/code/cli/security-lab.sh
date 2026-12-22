#!/usr/bin/env bash
# Lab 2 (part 1): lock the gate. TLS-only policy, a public policy that Block Public Access refuses,
# presigned GET/PUT URLs that expire, and an audit of every bucket in the account.
# Needs the lab bucket from 4.1.1. 💰 Cost: free (a few requests).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${LAB_ENV:-$HERE/../../../01-s3-fundamentals/code/cli/.lab41.env}"
[ -f "$ENV_FILE" ] || { echo "Run 01-s3-fundamentals/code/cli/s3-basics-lab.sh first."; exit 1; }
# shellcheck disable=SC1090
source "$ENV_FILE"
REGION="${REGION:-ap-south-1}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "1/6 Attach the TLS-only bucket policy"
sed "s/BUCKET_NAME/$BUCKET/g" "$HERE/tls-only-policy.json" > "$WORK/policy.json"
aws s3api put-bucket-policy --bucket "$BUCKET" --policy "file://$WORK/policy.json"
aws s3api get-bucket-policy-status --bucket "$BUCKET" --query 'PolicyStatus.IsPublic' --output text

echo "2/6 Upload an 'invoice' and prove: same signed URL works over HTTPS, is refused over HTTP"
echo "Invoice 1042 · Total INR 2,499" > "$WORK/invoice-1042.txt"
aws s3 cp "$WORK/invoice-1042.txt" "s3://$BUCKET/invoices/2026/12/invoice-1042.txt" --only-show-errors
URL=$(aws s3 presign "s3://$BUCKET/invoices/2026/12/invoice-1042.txt" --expires-in 300 --region "$REGION")
echo "    https: $(curl -s -o /dev/null -w '%{http_code}' "$URL")   (expect 200)"
echo "    http : $(curl -s -o /dev/null -w '%{http_code}' "${URL/https:/http:}")   (expect 403: DenyInsecureTransport)"

echo "3/6 A presigned URL that expires in 20 seconds"
SHORT=$(aws s3 presign "s3://$BUCKET/invoices/2026/12/invoice-1042.txt" --expires-in 20 --region "$REGION")
echo "    now : $(curl -s -o /dev/null -w '%{http_code}' "$SHORT")   (expect 200)"
sleep 25
echo "    +25s: $(curl -s -o /dev/null -w '%{http_code}' "$SHORT")   (expect 403: Request has expired)"

echo "4/6 Presigned PUT: a 'seller' uploads without any AWS credentials"
if python3 -c "import boto3" 2>/dev/null; then
  PUT_URL=$(python3 "$HERE/presign_demo.py" put --bucket "$BUCKET" --key images/uploads/S-778/front.jpg \
    --content-type image/jpeg --expires 300 --region "$REGION")
  head -c 5000 /dev/urandom > "$WORK/front.jpg"
  echo "    PUT : $(curl -s -o /dev/null -w '%{http_code}' -X PUT -H 'Content-Type: image/jpeg' \
    --data-binary "@$WORK/front.jpg" "$PUT_URL")   (expect 200)"
else
  echo "    skipped: pip install boto3 to run presign_demo.py"
fi

echo "5/6 Try to make invoices public: Block Public Access must refuse it"
sed "s/BUCKET_NAME/$BUCKET/g" "$HERE/bad-public-policy.json" > "$WORK/bad.json"
if aws s3api put-bucket-policy --bucket "$BUCKET" --policy "file://$WORK/bad.json" 2>"$WORK/err"; then
  echo "    ❌ the public policy was accepted! Turn Block Public Access back on now."
else
  echo "    refused as expected: $(grep -o 'AccessDenied' "$WORK/err" | head -1) (BlockPublicPolicy)"
fi
# Put the good policy back in case anything changed
aws s3api put-bucket-policy --bucket "$BUCKET" --policy "file://$WORK/policy.json"

echo "6/6 Audit every bucket in the account"
if python3 -c "import boto3" 2>/dev/null; then
  python3 "$HERE/s3_public_audit.py" --region "$REGION" || true
else
  python3 "$HERE/s3_public_audit.py" --sample "$HERE/sample-buckets.json" || true
fi
echo
echo "Next: Lab 2 part 2 (versioning) in 04-versioning-replication/code/cli/versioning-lab.sh"
