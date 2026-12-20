#!/usr/bin/env bash
# Optional (Lab 2 bonus): Cross-Region Replication Mumbai → Singapore for images/.
# Creates a replica bucket in ap-southeast-1 (versioned), an IAM role for S3, and a rule.
# 💰 Cost: inter-Region transfer $0.086/GB + replica storage. With a few KB of test images: < $0.01.
# Cleanup: ./replication-cleanup.sh (before ../../../01-s3-fundamentals/code/cli/cleanup.sh)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${LAB_ENV:-$HERE/../../../01-s3-fundamentals/code/cli/.lab41.env}"
[ -f "$ENV_FILE" ] || { echo "Run 01-s3-fundamentals/code/cli/s3-basics-lab.sh first."; exit 1; }
# shellcheck disable=SC1090
source "$ENV_FILE"
DR_REGION="ap-southeast-1"
ROLE="shopfast-lab41-replication"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
REPLICA="${BUCKET}-sg"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "1/5 Replica bucket $REPLICA in $DR_REGION (versioning on)"
aws s3api create-bucket --bucket "$REPLICA" --region "$DR_REGION" \
  --create-bucket-configuration "LocationConstraint=$DR_REGION" --output text >/dev/null
aws s3api put-bucket-versioning --bucket "$REPLICA" --versioning-configuration Status=Enabled
aws s3api put-bucket-tagging --bucket "$REPLICA" --tagging 'TagSet=[{Key=Project,Value=shopfast-lab41}]'
echo "REPLICA=$REPLICA" >> "$ENV_FILE"

echo "2/5 IAM role S3 assumes to replicate (least privilege)"
cat > "$WORK/trust.json" <<JSON
{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"s3.amazonaws.com"},"Action":"sts:AssumeRole",
 "Condition":{"StringEquals":{"aws:SourceAccount":"$ACCOUNT_ID"}}}]}
JSON
cat > "$WORK/perm.json" <<JSON
{"Version":"2012-10-17","Statement":[
 {"Effect":"Allow","Action":["s3:GetReplicationConfiguration","s3:ListBucket"],"Resource":"arn:aws:s3:::$BUCKET"},
 {"Effect":"Allow","Action":["s3:GetObjectVersionForReplication","s3:GetObjectVersionAcl","s3:GetObjectVersionTagging"],"Resource":"arn:aws:s3:::$BUCKET/*"},
 {"Effect":"Allow","Action":["s3:ReplicateObject","s3:ReplicateDelete","s3:ReplicateTags"],"Resource":"arn:aws:s3:::$REPLICA/*"}]}
JSON
aws iam create-role --role-name "$ROLE" --assume-role-policy-document "file://$WORK/trust.json" \
  --tags Key=Project,Value=shopfast-lab41 --query Role.Arn --output text
aws iam put-role-policy --role-name "$ROLE" --policy-name replicate-images --policy-document "file://$WORK/perm.json"
sleep 10   # IAM is eventually consistent

echo "3/5 Replication rule: images/ → Singapore, Standard-IA, delete markers too"
sed -e "s/<YOUR_ACCOUNT_ID>/$ACCOUNT_ID/" -e "s/<REPLICA_BUCKET>/$REPLICA/" "$HERE/replication.json" > "$WORK/repl.json"
aws s3api put-bucket-replication --bucket "$BUCKET" --replication-configuration "file://$WORK/repl.json"

echo "4/5 Upload a NEW image (old ones are not replicated without Batch Replication)"
head -c 3000 /dev/urandom > "$WORK/new.webp"
aws s3 cp "$WORK/new.webp" "s3://$BUCKET/images/products/3001/front-800.webp" --only-show-errors

echo "5/5 Wait for ReplicationStatus = COMPLETED (usually seconds to a few minutes)"
for _ in $(seq 1 30); do
  S=$(aws s3api head-object --bucket "$BUCKET" --key images/products/3001/front-800.webp --query ReplicationStatus --output text)
  echo "    $S"; [ "$S" = "COMPLETED" ] && break; sleep 10
done
aws s3 ls "s3://$REPLICA/images/products/" --recursive --region "$DR_REGION"
