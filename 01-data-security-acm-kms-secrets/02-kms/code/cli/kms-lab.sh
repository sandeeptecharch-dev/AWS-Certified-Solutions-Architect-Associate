#!/usr/bin/env bash
# Lab 2: create a customer managed key, encrypt/decrypt with an encryption context,
# show that a wrong context fails, and generate a data key for envelope encryption.
# 💰 Cost: $1/month for the key, billed hourly (~$0.0014/hour) until you schedule deletion
#    (no charge while pending deletion). Requests here are inside the 20,000/month free tier.
set -euo pipefail

REGION="${AWS_REGION:-ap-south-1}"
ALIAS="alias/shopfast-lab111"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "1/6 Create the key"
KEY_ID=$(aws kms create-key --region "$REGION" \
  --description "ShopFast lab 11.1 data key (safe to delete)" \
  --tags TagKey=Project,TagValue=shopfast-lab111 TagKey=Owner,TagValue=student \
  --query KeyMetadata.KeyId --output text)
echo "KEY_ID=$KEY_ID" > .lab-kms.env
echo "    $KEY_ID"

echo "2/6 Alias + yearly rotation"
aws kms create-alias --region "$REGION" --alias-name "$ALIAS" --target-key-id "$KEY_ID"
aws kms enable-key-rotation --region "$REGION" --key-id "$KEY_ID" --rotation-period-in-days 365
aws kms get-key-rotation-status --region "$REGION" --key-id "$KEY_ID" \
  --query '{Enabled:KeyRotationEnabled,PeriodDays:RotationPeriodInDays,Next:NextRotationDate}' --output table

echo "3/6 Encrypt a small file (max 4 KB) with encryption context purpose=coupons"
printf 'DIWALI50\nBIGBILLION25\n' > "$WORK/coupons.txt"
aws kms encrypt --region "$REGION" --key-id "$ALIAS" --plaintext "fileb://$WORK/coupons.txt" \
  --encryption-context purpose=coupons --query CiphertextBlob --output text | base64 -d > coupons.enc
echo "    coupons.enc is $(wc -c < coupons.enc) bytes of ciphertext"

echo "4/6 Decrypt with the right context"
aws kms decrypt --region "$REGION" --ciphertext-blob fileb://coupons.enc \
  --encryption-context purpose=coupons --query Plaintext --output text | base64 -d

echo "5/6 Decrypt with the WRONG context (should fail with InvalidCiphertextException)"
if aws kms decrypt --region "$REGION" --ciphertext-blob fileb://coupons.enc \
     --encryption-context purpose=invoices --query Plaintext --output text >/dev/null 2>"$WORK/err"; then
  echo "    unexpected: it worked"
else
  echo "    failed as expected: $(grep -o 'InvalidCiphertextException' "$WORK/err" | head -1)"
fi

echo "6/6 Generate a data key (envelope encryption)"
aws kms generate-data-key --region "$REGION" --key-id "$ALIAS" --key-spec AES_256 \
  --query '{KeyId:KeyId,EncryptedDataKeyPrefix:CiphertextBlob}' --output json | cut -c1-120
echo
echo "Next: python3 envelope_demo.py encrypt --key-id $ALIAS --in <file>   (needs boto3 + cryptography)"
echo "Cleanup: ./cleanup.sh"
