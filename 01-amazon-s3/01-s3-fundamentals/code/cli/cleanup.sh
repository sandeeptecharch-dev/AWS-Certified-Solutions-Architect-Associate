#!/usr/bin/env bash
# 🧹 Delete EVERYTHING in the shared lab bucket (all versions, delete markers, unfinished
# multipart uploads), then the bucket itself. Run this once, after the last 4.1 lab.
# Labs 4.1.4 and 4.1.5 have their own cleanup for the replica bucket and CloudFront.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="$HERE/.lab41.env"
[ -f "$ENV_FILE" ] || { echo "No .lab41.env here, nothing to clean."; exit 0; }
# shellcheck disable=SC1090
source "$ENV_FILE"
REGION="${REGION:-ap-south-1}"

empty_bucket() {
  local b="$1"
  echo "Emptying $b (all versions + delete markers)"
  # Abort unfinished multipart uploads (they are billed but invisible in the console)
  aws s3api list-multipart-uploads --bucket "$b" --query 'Uploads[].[Key,UploadId]' --output text 2>/dev/null |
    while read -r key id; do
      [ -n "${id:-}" ] && [ "$key" != "None" ] && aws s3api abort-multipart-upload --bucket "$b" --key "$key" --upload-id "$id"
    done
  # Delete versions and delete markers in pages of up to 1000
  while true; do
    batch=$(aws s3api list-object-versions --bucket "$b" --max-items 1000 --output json \
      --query '{Objects: [Versions[].{Key:Key,VersionId:VersionId}, DeleteMarkers[].{Key:Key,VersionId:VersionId}][] }')
    count=$(echo "$batch" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)["Objects"] or []))')
    [ "$count" -eq 0 ] && break
    echo "$batch" | python3 -c 'import json,sys; d=json.load(sys.stdin); d["Quiet"]=True; print(json.dumps(d))' > /tmp/lab41-delete.json
    aws s3api delete-objects --bucket "$b" --delete file:///tmp/lab41-delete.json >/dev/null
    echo "  deleted $count"
  done
  rm -f /tmp/lab41-delete.json
}

empty_bucket "$BUCKET"
aws s3api delete-bucket --bucket "$BUCKET" --region "$REGION"
echo "Deleted bucket $BUCKET"
rm -f "$ENV_FILE"
aws configure set default.s3.multipart_chunksize 8MB   # back to the CLI default
echo "Done."
