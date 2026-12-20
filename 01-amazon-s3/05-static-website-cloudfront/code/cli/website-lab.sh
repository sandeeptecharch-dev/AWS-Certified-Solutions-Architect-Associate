#!/usr/bin/env bash
# Lab 3: ShopFast landing page on a PRIVATE S3 bucket behind CloudFront with OAC.
# Creates: site bucket (Mumbai), OAC, distribution, bucket policy (only this distribution), first deploy.
# 💰 Cost: $0 inside the CloudFront free tier (1 TB + 10M requests/month) and S3 free tier.
#    A distribution takes ~5 minutes to deploy and ~15 minutes to disable + delete in cleanup.
# Cleanup: ./website-cleanup.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${LAB_ENV:-$HERE/../../../01-s3-fundamentals/code/cli/.lab41.env}"
[ -f "$ENV_FILE" ] || { echo "Run 01-s3-fundamentals/code/cli/s3-basics-lab.sh first."; exit 1; }
# shellcheck disable=SC1090
source "$ENV_FILE"
REGION="${REGION:-ap-south-1}"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
SITE_BUCKET="${BUCKET}-site"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
CACHING_OPTIMIZED="658327ea-f89d-4fab-a63d-7e88639e58f6"   # AWS managed cache policy
SECURITY_HEADERS="67f7725c-6f97-4210-82d7-5512b31e9d03"    # AWS managed response headers policy

echo "1/6 Private site bucket $SITE_BUCKET (Block Public Access stays ON)"
aws s3api create-bucket --bucket "$SITE_BUCKET" --region "$REGION" \
  --create-bucket-configuration "LocationConstraint=$REGION" --output text >/dev/null
aws s3api put-bucket-tagging --bucket "$SITE_BUCKET" --tagging 'TagSet=[{Key=Project,Value=shopfast-lab41}]'
echo "SITE_BUCKET=$SITE_BUCKET" >> "$ENV_FILE"

echo "2/6 Origin Access Control (CloudFront signs requests to S3 with SigV4)"
OAC_ID=$(aws cloudfront create-origin-access-control --origin-access-control-config \
  "Name=shopfast-lab41-oac,Description=lab41,SigningProtocol=sigv4,SigningBehavior=always,OriginAccessControlOriginType=s3" \
  --query OriginAccessControl.Id --output text)
echo "OAC_ID=$OAC_ID" >> "$ENV_FILE"

echo "3/6 Distribution: REST origin + OAC, HTTP→HTTPS, CachingOptimized, security headers, SPA errors"
cat > "$WORK/dist.json" <<JSON
{
  "CallerReference": "shopfast-lab41-$(date +%s)",
  "Comment": "ShopFast lab 4.1 landing page",
  "Enabled": true,
  "DefaultRootObject": "index.html",
  "PriceClass": "PriceClass_200",
  "HttpVersion": "http2and3",
  "Origins": {"Quantity": 1, "Items": [{
    "Id": "site-s3",
    "DomainName": "$SITE_BUCKET.s3.$REGION.amazonaws.com",
    "OriginAccessControlId": "$OAC_ID",
    "S3OriginConfig": {"OriginAccessIdentity": ""}
  }]},
  "DefaultCacheBehavior": {
    "TargetOriginId": "site-s3",
    "ViewerProtocolPolicy": "redirect-to-https",
    "CachePolicyId": "$CACHING_OPTIMIZED",
    "ResponseHeadersPolicyId": "$SECURITY_HEADERS",
    "Compress": true,
    "AllowedMethods": {"Quantity": 2, "Items": ["GET", "HEAD"]}
  },
  "CustomErrorResponses": {"Quantity": 2, "Items": [
    {"ErrorCode": 403, "ResponsePagePath": "/index.html", "ResponseCode": "200", "ErrorCachingMinTTL": 10},
    {"ErrorCode": 404, "ResponsePagePath": "/index.html", "ResponseCode": "200", "ErrorCachingMinTTL": 10}
  ]}
}
JSON
read -r DIST_ID DIST_DOMAIN DIST_ARN < <(aws cloudfront create-distribution --distribution-config "file://$WORK/dist.json" \
  --query 'Distribution.[Id,DomainName,ARN]' --output text)
{ echo "DIST_ID=$DIST_ID"; echo "DIST_DOMAIN=$DIST_DOMAIN"; } >> "$ENV_FILE"
aws cloudfront tag-resource --resource "$DIST_ARN" --tags 'Items=[{Key=Project,Value=shopfast-lab41}]'
echo "    $DIST_ID  https://$DIST_DOMAIN"

echo "4/6 Bucket policy: only THIS distribution may read"
cat > "$WORK/policy.json" <<JSON
{"Version":"2012-10-17","Statement":[
 {"Sid":"AllowCloudFrontOAC","Effect":"Allow","Principal":{"Service":"cloudfront.amazonaws.com"},
  "Action":"s3:GetObject","Resource":"arn:aws:s3:::$SITE_BUCKET/*",
  "Condition":{"StringEquals":{"AWS:SourceArn":"arn:aws:cloudfront::$ACCOUNT_ID:distribution/$DIST_ID"}}},
 {"Sid":"DenyInsecureTransport","Effect":"Deny","Principal":"*","Action":"s3:*",
  "Resource":["arn:aws:s3:::$SITE_BUCKET","arn:aws:s3:::$SITE_BUCKET/*"],
  "Condition":{"Bool":{"aws:SecureTransport":"false"}}}]}
JSON
aws s3api put-bucket-policy --bucket "$SITE_BUCKET" --policy "file://$WORK/policy.json"

echo "5/6 First deploy"
"$HERE/deploy-site.sh" "$HERE/site"

echo "6/6 Wait for the distribution to deploy (about 5 minutes)"
aws cloudfront wait distribution-deployed --id "$DIST_ID"
echo "    CloudFront : $(curl -s -o /dev/null -w '%{http_code}' "https://$DIST_DOMAIN/")   (expect 200)"
echo "    S3 direct  : $(curl -s -o /dev/null -w '%{http_code}' "https://$SITE_BUCKET.s3.$REGION.amazonaws.com/index.html")   (expect 403)"
echo "    Deep link  : $(curl -s -o /dev/null -w '%{http_code}' "https://$DIST_DOMAIN/orders/1042")   (expect 200 via SPA error mapping)"
echo
echo "Open https://$DIST_DOMAIN in a browser. Cleanup when done: ./website-cleanup.sh"
