#!/usr/bin/env bash
# Lab 1 part B (optional, free): request a real DNS-validated public certificate.
# Needs: a domain you own. If it is in Route 53, pass the hosted zone ID and the CNAME is created for you.
# Usage: ./request-public-cert.sh <domain> [hosted-zone-id]
#   e.g. ./request-public-cert.sh api.example.in Z0123456789ABCDEFGHIJ
set -euo pipefail

REGION="${AWS_REGION:-ap-south-1}"
DOMAIN="${1:?usage: $0 <domain> [hosted-zone-id]}"
ZONE_ID="${2:-}"

CERT_ARN=$(aws acm request-certificate --region "$REGION" --domain-name "$DOMAIN" \
  --validation-method DNS --key-algorithm EC_prime256v1 \
  --tags Key=Project,Value=shopfast-lab111 Key=Name,Value=lab-public \
  --query CertificateArn --output text)
echo "PUBLIC_CERT_ARN=$CERT_ARN" >> .lab-acm.env
echo "Requested: $CERT_ARN"

# ACM needs a few seconds to produce the validation record
for _ in $(seq 1 12); do
  NAME=$(aws acm describe-certificate --region "$REGION" --certificate-arn "$CERT_ARN" \
    --query 'Certificate.DomainValidationOptions[0].ResourceRecord.Name' --output text)
  [ "$NAME" != "None" ] && break
  sleep 5
done
VALUE=$(aws acm describe-certificate --region "$REGION" --certificate-arn "$CERT_ARN" \
  --query 'Certificate.DomainValidationOptions[0].ResourceRecord.Value' --output text)
echo "Validation CNAME:  $NAME  ->  $VALUE"

if [ -n "$ZONE_ID" ]; then
  aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" --change-batch "{
    \"Comment\": \"ACM validation for $DOMAIN (keep forever: needed for renewal)\",
    \"Changes\": [{\"Action\": \"UPSERT\", \"ResourceRecordSet\": {
      \"Name\": \"$NAME\", \"Type\": \"CNAME\", \"TTL\": 300,
      \"ResourceRecords\": [{\"Value\": \"$VALUE\"}]}}]}" --query 'ChangeInfo.Status' --output text
  echo "Waiting for ACM to issue the certificate (usually < 5 minutes)..."
  aws acm wait certificate-validated --region "$REGION" --certificate-arn "$CERT_ARN"
  aws acm describe-certificate --region "$REGION" --certificate-arn "$CERT_ARN" \
    --query 'Certificate.[Status,NotBefore,NotAfter,RenewalEligibility]' --output table
else
  echo "Add the CNAME above at your DNS provider, then run:"
  echo "  aws acm wait certificate-validated --region $REGION --certificate-arn $CERT_ARN"
fi
