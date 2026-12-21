#!/usr/bin/env bash
# 🧹 Lab 2 cleanup: delete the lab trail and its bucket (all versions). Run after 03-aws-config cleanup.
set -euo pipefail
CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/../../../01-systems-manager/code/cli/.lab112.env"
[ -f "$STATE_FILE" ] || { echo "No state file, nothing to clean."; exit 0; }
# shellcheck disable=SC1090
source "$STATE_FILE"
export AWS_REGION

if [ -n "${CT_TRAIL:-}" ]; then
  echo "Deleting trail $CT_TRAIL"
  aws cloudtrail stop-logging --name "$CT_TRAIL" 2>/dev/null || true
  aws cloudtrail delete-trail --name "$CT_TRAIL" || true
fi

if [ -n "${SG:-}" ]; then
  echo "Closing port 22 on $SG (if Lab 3 did not already)"
  aws ec2 revoke-security-group-ingress --group-id "$SG" \
    --ip-permissions 'IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges=[{CidrIp=0.0.0.0/0}]' >/dev/null 2>&1 || true
fi

if [ -n "${CT_BUCKET:-}" ]; then
  echo "Emptying and deleting bucket $CT_BUCKET (versioned: every version and delete marker)"
  python3 - "$CT_BUCKET" <<'PY'
import subprocess, json, sys
bucket = sys.argv[1]
while True:
    out = subprocess.run(["aws", "s3api", "list-object-versions", "--bucket", bucket, "--max-items", "500",
                          "--output", "json"], capture_output=True, text=True, check=True).stdout
    data = json.loads(out or "{}")
    objs = [{"Key": o["Key"], "VersionId": o["VersionId"]}
            for o in data.get("Versions", []) + data.get("DeleteMarkers", [])]
    if not objs:
        break
    subprocess.run(["aws", "s3api", "delete-objects", "--bucket", bucket, "--delete",
                    json.dumps({"Objects": objs, "Quiet": True})], check=True)
PY
  aws s3api delete-bucket --bucket "$CT_BUCKET" || true
fi

sed -i.bak '/^CT_/d' "$STATE_FILE" && rm -f "$STATE_FILE.bak"
rm -f "$CLI_DIR/events.json" "$CLI_DIR/.trail-bucket-policy.json"
echo "Done. Event history (90 days, free) still shows everything you did: that is the point."
