#!/usr/bin/env bash
# Lab 1 (free): create a 7-day self-signed certificate with openssl and IMPORT it into ACM.
# Shows: imported certificates are stored but never renewed by ACM, and how to read expiry.
# Cost: $0 (imported certificates are free). No domain needed.
# Usage: ./import-selfsigned-cert.sh [days-valid]   (default 7)
set -euo pipefail

REGION="${AWS_REGION:-ap-south-1}"
DAYS="${1:-7}"
CN="lab.shopfast.internal"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT   # private key never stays on disk after the script

echo "1/3 Creating a ${DAYS}-day ECDSA P-256 self-signed certificate for ${CN}"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -days "$DAYS" \
  -subj "/C=IN/ST=Maharashtra/L=Mumbai/O=ShopFast Lab/CN=${CN}" \
  -addext "subjectAltName=DNS:${CN}" 2>/dev/null

echo "2/3 Importing into ACM (${REGION})"
CERT_ARN=$(aws acm import-certificate --region "$REGION" \
  --certificate "fileb://$WORK/cert.pem" --private-key "fileb://$WORK/key.pem" \
  --tags Key=Project,Value=shopfast-lab111 Key=Name,Value=lab-selfsigned \
  --query CertificateArn --output text)
echo "CERT_ARN=$CERT_ARN" > .lab-acm.env

echo "3/3 What ACM knows about it"
aws acm describe-certificate --region "$REGION" --certificate-arn "$CERT_ARN" \
  --query 'Certificate.{Domain:DomainName,Type:Type,Status:Status,NotAfter:NotAfter,Renewal:RenewalEligibility,InUseBy:InUseBy}' \
  --output table

cat <<MSG

Saved CERT_ARN in .lab-acm.env
Notice: Type = IMPORTED, RenewalEligibility = INELIGIBLE. ACM will NOT renew this one.
The DaysToExpiry metric (AWS/CertificateManager) appears in CloudWatch within ~24 hours.
Run: python3 cert_expiry_check.py --region $REGION
Cleanup: ./cleanup.sh
MSG
