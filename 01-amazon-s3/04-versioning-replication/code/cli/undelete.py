#!/usr/bin/env python3
"""Undo a mass delete in a VERSIONED bucket: remove the delete markers that are the
latest version of each key under a prefix. Older versions become current again.

DRY RUN by default. Add --apply to really delete the markers.
Optional --since 2026-12-20T18:00:00Z only removes markers created after that time
(so you don't resurrect files that were deleted on purpose last month).

Usage:
  python3 undelete.py --bucket <BUCKET> --prefix images/products/                 # dry run
  python3 undelete.py --bucket <BUCKET> --prefix images/products/ --apply
  python3 undelete.py --sample sample-versions.json --prefix images/              # offline
IAM needed: s3:ListBucketVersions, s3:DeleteObjectVersion.
"""
import argparse
import json
import sys
from datetime import datetime, timezone


def parse_time(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00")) if s else None


def markers_to_remove(pages, prefix, since=None):
    """pages: iterable of list_object_versions responses. Returns [(key, version_id, last_modified)]."""
    out = []
    for page in pages:
        for dm in page.get("DeleteMarkers", []) or []:
            if not dm.get("IsLatest") or not dm["Key"].startswith(prefix):
                continue
            lm = dm["LastModified"]
            lm = lm if isinstance(lm, datetime) else parse_time(lm)
            if since and lm < since:
                continue
            out.append((dm["Key"], dm["VersionId"], lm))
    return out


def live_pages(s3, bucket, prefix):
    paginator = s3.get_paginator("list_object_versions")
    yield from paginator.paginate(Bucket=bucket, Prefix=prefix)


def main(argv):
    p = argparse.ArgumentParser(description="Remove latest delete markers under a prefix (undo rm --recursive).")
    p.add_argument("--bucket")
    p.add_argument("--prefix", default="")
    p.add_argument("--since", help="only markers newer than this ISO time, e.g. 2026-12-20T18:00:00Z")
    p.add_argument("--region", default="ap-south-1")
    p.add_argument("--apply", action="store_true", help="really delete the markers")
    p.add_argument("--sample", help="offline: JSON file shaped like list-object-versions output")
    a = p.parse_args(argv)
    since = parse_time(a.since)

    if a.sample:
        pages = [json.load(open(a.sample))]
        s3 = None
    else:
        if not a.bucket:
            p.error("--bucket is required (or use --sample)")
        import boto3
        s3 = boto3.client("s3", region_name=a.region)
        pages = live_pages(s3, a.bucket, a.prefix)

    todo = markers_to_remove(pages, a.prefix, since)
    print(f"{len(todo)} delete marker(s) to remove under '{a.prefix}'" + (f" newer than {a.since}" if since else ""))
    for key, vid, lm in todo[:20]:
        print(f"  {lm:%Y-%m-%d %H:%M:%S}  {key}  (marker {vid[:12]}…)")
    if len(todo) > 20:
        print(f"  … and {len(todo) - 20} more")
    if not a.apply or s3 is None:
        print("Dry run. Nothing changed. Re-run with --apply to restore." if todo else "Nothing to do.")
        return 0
    for i in range(0, len(todo), 1000):  # DeleteObjects takes up to 1000 keys per call
        batch = [{"Key": k, "VersionId": v} for k, v, _ in todo[i:i + 1000]]
        resp = s3.delete_objects(Bucket=a.bucket, Delete={"Objects": batch, "Quiet": True})
        for err in resp.get("Errors", []):
            print(f"  ERROR {err['Key']}: {err['Code']}")
    print(f"✅ Removed {len(todo)} delete marker(s). The previous versions are current again.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
