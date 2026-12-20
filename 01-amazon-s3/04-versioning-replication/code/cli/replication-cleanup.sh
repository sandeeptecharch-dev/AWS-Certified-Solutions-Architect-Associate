#!/usr/bin/env bash
# 🧹 Remove the replication rule, the Singapore replica bucket (all versions) and the IAM role.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${LAB_ENV:-$HERE/../../../01-s3-fundamentals/code/cli/.lab41.env}"
[ -f "$ENV_FILE" ] || { echo "No .lab41.env, nothing to clean."; exit 0; }
# shellcheck disable=SC1090
source "$ENV_FILE"
[ -n "${REPLICA:-}" ] || { echo "No replica recorded, nothing to clean."; exit 0; }
aws s3api delete-bucket-replication --bucket "$BUCKET" || true
python3 - "$REPLICA" <<'PY'
import sys, boto3
b = boto3.resource("s3", region_name="ap-southeast-1").Bucket(sys.argv[1])
b.object_versions.delete()      # all versions + delete markers
b.delete()
print("deleted bucket", sys.argv[1])
PY
aws iam delete-role-policy --role-name shopfast-lab41-replication --policy-name replicate-images || true
aws iam delete-role --role-name shopfast-lab41-replication || true
sed -i.bak '/^REPLICA=/d' "$ENV_FILE" && rm -f "$ENV_FILE.bak"
echo "Done."
