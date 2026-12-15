#!/usr/bin/env python3
"""Day 4 - Walk the trailer park: which EBS volumes and snapshots waste money or lack a lock?

City analogy: the garage inspector walks every trailer and photocopy in the archive and asks:
  - Is this trailer hitched to a car?           (unattached volumes still cost money)
  - Is it an old gp2 trailer?                   (gp3 gives 3,000 IOPS free and costs ~20% less)
  - Does it have a lock?                        (unencrypted volumes and snapshots)
  - Is this photocopy very old?                 (old snapshots pile up silently)

Usage:
    python3 ebs_report.py                     # current Region
    python3 ebs_report.py --region eu-west-1
    python3 ebs_report.py --snapshot-days 90  # flag snapshots older than 90 days (default 180)

Needs: boto3, ec2:DescribeVolumes, ec2:DescribeSnapshots. Free and read-only.
Prices are rough us-east-1 list prices, for a feel only. Check the EBS pricing page.
"""
import argparse
from datetime import datetime, timedelta, timezone

import boto3

PRICE_GB = {"gp3": 0.08, "gp2": 0.10, "io1": 0.125, "io2": 0.125, "st1": 0.045, "sc1": 0.015, "standard": 0.05}


def gp2_iops(size):
    return min(max(100, 3 * size), 16000)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--region")
    ap.add_argument("--snapshot-days", type=int, default=180)
    a = ap.parse_args()
    ec2 = boto3.client("ec2", region_name=a.region)
    region = ec2.meta.region_name
    print(f"EBS report for {region}\n")

    findings, total = [], 0.0
    for page in ec2.get_paginator("describe_volumes").paginate():
        for v in page["Volumes"]:
            vid, size, vtype = v["VolumeId"], v["Size"], v["VolumeType"]
            name = next((t["Value"] for t in v.get("Tags", []) if t["Key"] == "Name"), "")
            month = size * PRICE_GB.get(vtype, 0.1)
            total += month
            label = f"{vid} {name:<18} {vtype:<4} {size:>5} GiB {v['AvailabilityZone']}"
            if v["State"] == "available":
                findings.append(("WASTE", label, f"not attached to any car: ~${month:.2f}/month for nothing"))
            if vtype == "gp2":
                save = size * (PRICE_GB["gp2"] - PRICE_GB["gp3"])
                note = f"move to gp3 (modify-volume, no downtime): save ~${save:.2f}/month"
                if gp2_iops(size) > 3000:
                    note += f", set gp3 IOPS to {gp2_iops(size)} to match"
                findings.append(("SAVE", label, note))
            if not v["Encrypted"]:
                findings.append(("LOCK", label, "unencrypted: snapshot -> copy with encryption -> new volume"))

    cutoff = datetime.now(timezone.utc) - timedelta(days=a.snapshot_days)
    snaps = 0
    for page in ec2.get_paginator("describe_snapshots").paginate(OwnerIds=["self"]):
        for s in page["Snapshots"]:
            snaps += 1
            label = f"{s['SnapshotId']} from {s.get('VolumeId', '?')} {s['VolumeSize']:>5} GiB"
            if s["StartTime"] < cutoff and s.get("StorageTier", "standard") == "standard":
                findings.append(("OLD", label, f"older than {a.snapshot_days} days: delete, or archive (~75% cheaper)"))
            if not s["Encrypted"]:
                findings.append(("LOCK", label, "unencrypted snapshot"))

    for kind, label, note in sorted(findings):
        print(f"[{kind:<5}] {label}\n         {note}")
    if not findings:
        print("Nothing to flag. Tidy trailer park.")
    print(f"\nVolumes cost roughly ${total:.2f}/month (storage only). Snapshots owned: {snaps}.")
    print("Tip: turn on 'EBS encryption by default' (EC2 console -> Settings -> Data protection and security).")


if __name__ == "__main__":
    main()
