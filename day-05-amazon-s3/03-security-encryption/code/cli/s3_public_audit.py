#!/usr/bin/env python3
"""Audit S3 buckets for the ShopFast security baseline (read-only).

Checks per bucket: Block Public Access (all 4), ACLs disabled (BucketOwnerEnforced),
default encryption (and Bucket Key for SSE-KMS), TLS-only policy, public policy, versioning.

Usage:
  python3 s3_public_audit.py --region ap-south-1          # live: needs s3:GetBucket*/ListAllMyBuckets
  python3 s3_public_audit.py --sample sample-buckets.json # offline practice
Exit code 1 if any bucket is PUBLIC (useful in CI).
"""
import argparse
import json
import sys


def has_tls_only(policy_json):
    """True if the policy has a Deny on aws:SecureTransport = false."""
    if not policy_json:
        return False
    for st in json.loads(policy_json).get("Statement", []):
        cond = st.get("Condition", {}).get("Bool", {})
        if st.get("Effect") == "Deny" and str(cond.get("aws:SecureTransport", "")).lower() == "false":
            return True
    return False


def collect_live(region):
    import boto3
    from botocore.exceptions import ClientError
    s3 = boto3.client("s3", region_name=region)

    def safe(fn, default, **kw):
        try:
            return fn(**kw)
        except ClientError:
            return default

    out = []
    for b in s3.list_buckets()["Buckets"]:
        n = b["Name"]
        bpa = safe(s3.get_public_access_block, {}, Bucket=n).get("PublicAccessBlockConfiguration", {})
        own = safe(s3.get_bucket_ownership_controls, {}, Bucket=n)
        enc = safe(s3.get_bucket_encryption, {}, Bucket=n)
        rule = (enc.get("ServerSideEncryptionConfiguration", {}).get("Rules") or [{}])[0]
        pol = safe(s3.get_bucket_policy, {}, Bucket=n).get("Policy")
        status = safe(s3.get_bucket_policy_status, {}, Bucket=n).get("PolicyStatus", {})
        ver = safe(s3.get_bucket_versioning, {}, Bucket=n).get("Status", "Disabled")
        out.append({
            "name": n,
            "bpa": [bpa.get(k, False) for k in ("BlockPublicAcls", "IgnorePublicAcls", "BlockPublicPolicy", "RestrictPublicBuckets")],
            "ownership": (own.get("OwnershipControls", {}).get("Rules") or [{}])[0].get("ObjectOwnership", "none"),
            "encryption": rule.get("ApplyServerSideEncryptionByDefault", {}).get("SSEAlgorithm", "none"),
            "bucket_key": rule.get("BucketKeyEnabled", False),
            "policy_is_public": status.get("IsPublic", False),
            "tls_only": has_tls_only(pol),
            "versioning": ver,
        })
    return out


def findings(b):
    f = []
    if b["policy_is_public"]:
        f.append(("CRITICAL", "bucket policy is PUBLIC"))
    if not all(b["bpa"]):
        f.append(("HIGH", "Block Public Access not fully on"))
    if b["ownership"] != "BucketOwnerEnforced":
        f.append(("MEDIUM", f"ACLs enabled (ownership={b['ownership']})"))
    if not b["tls_only"]:
        f.append(("MEDIUM", "no TLS-only (aws:SecureTransport) deny"))
    if b["encryption"] == "aws:kms" and not b["bucket_key"]:
        f.append(("LOW", "SSE-KMS without Bucket Key (higher KMS cost)"))
    if b["versioning"] != "Enabled":
        f.append(("LOW", f"versioning {b['versioning']}"))
    return f


def main(argv):
    p = argparse.ArgumentParser(description="ShopFast S3 security baseline audit")
    p.add_argument("--region", default="ap-south-1")
    p.add_argument("--sample", help="JSON file with bucket facts (offline mode)")
    a = p.parse_args(argv)
    buckets = json.load(open(a.sample)) if a.sample else collect_live(a.region)
    public = 0
    for b in buckets:
        fs = findings(b)
        mark = "✅" if not fs else ("🚨" if fs[0][0] == "CRITICAL" else "⚠️ ")
        print(f"{mark} {b['name']}")
        for sev, msg in fs:
            print(f"     {sev:<8} {msg}")
        public += any(s == "CRITICAL" for s, _ in fs)
    print(f"\n{len(buckets)} buckets checked, {public} public.")
    return 1 if public else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
