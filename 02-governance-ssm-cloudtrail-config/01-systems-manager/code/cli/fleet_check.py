#!/usr/bin/env python3
"""fleet_check.py: which ShopFast servers can Systems Manager reach, and are they patched?

Joins three views of the fleet:
  1. EC2         (describe_instances)              -> every running server
  2. SSM         (describe_instance_information)   -> servers whose SSM Agent checks in
  3. Patch state (describe_instance_patch_states)  -> missing / failed patches

and prints one verdict per server: OK, UNMANAGED (with the likely reason), STALE, or UNPATCHED.

Usage:
  python3 fleet_check.py --sample sample-fleet.json     # offline, no AWS needed
  python3 fleet_check.py --region ap-south-1            # live (needs boto3 + read-only EC2/SSM permissions)
"""
import argparse
import json
import sys

MIN_AGENT = (3, 3, 0)  # agents older than this miss newer features (DHMC diagnosis, etc.)


def version_tuple(v):
    try:
        return tuple(int(x) for x in v.split(".")[:3])
    except (AttributeError, ValueError):
        return (0, 0, 0)


def load_live(region):
    import boto3  # imported here so --sample works without boto3

    ec2 = boto3.client("ec2", region_name=region)
    ssm = boto3.client("ssm", region_name=region)
    instances = []
    for page in ec2.get_paginator("describe_instances").paginate(
        Filters=[{"Name": "instance-state-name", "Values": ["running"]}]
    ):
        for r in page["Reservations"]:
            instances.extend(r["Instances"])
    managed = []
    for page in ssm.get_paginator("describe_instance_information").paginate():
        managed.extend(page["InstanceInformationList"])
    ids = [i["InstanceId"] for i in managed]
    patch_states = []
    for start in range(0, len(ids), 50):  # API takes at most 50 IDs
        patch_states.extend(
            ssm.describe_instance_patch_states(InstanceIds=ids[start:start + 50])["InstancePatchStates"]
        )
    return {"instances": instances, "managed": managed, "patch_states": patch_states}


def name_of(inst):
    for t in inst.get("Tags", []):
        if t["Key"] == "Name":
            return t["Value"]
    return "-"


def why_unmanaged(inst):
    reasons = []
    if not inst.get("IamInstanceProfile"):
        reasons.append("no instance profile (and DHMC off?)")
    if inst.get("MetadataOptions", {}).get("HttpTokens") != "required":
        reasons.append("IMDSv1 allowed (DHMC needs IMDSv2)")
    if not inst.get("PublicIpAddress"):
        reasons.append("private: needs NAT or ssm/ssmmessages/ec2messages endpoints")
    return "; ".join(reasons) or "agent not installed or stopped? run the console 'Diagnose' check"


def check(data):
    managed = {m["InstanceId"]: m for m in data.get("managed", [])}
    patches = {p["InstanceId"]: p for p in data.get("patch_states", [])}
    rows = []
    for inst in data["instances"]:
        iid = inst["InstanceId"]
        m = managed.get(iid)
        if not m:
            rows.append((iid, name_of(inst), "UNMANAGED", why_unmanaged(inst)))
            continue
        if m.get("PingStatus") != "Online":
            rows.append((iid, name_of(inst), "STALE", f"ping {m.get('PingStatus')}: agent stopped or network lost"))
            continue
        notes = []
        if version_tuple(m.get("AgentVersion", "0")) < MIN_AGENT:
            notes.append(f"old agent {m.get('AgentVersion')}")
        p = patches.get(iid)
        if p is None:
            notes.append("never scanned: run AWS-RunPatchBaseline Scan")
            verdict = "UNPATCHED"
        elif p.get("MissingCount", 0) or p.get("FailedCount", 0):
            notes.append(f"missing {p.get('MissingCount', 0)}, failed {p.get('FailedCount', 0)}")
            verdict = "UNPATCHED"
        else:
            verdict = "OK"
        rows.append((iid, name_of(inst), verdict, "; ".join(notes) or "managed + patched"))
    return rows


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    src = ap.add_mutually_exclusive_group(required=True)
    src.add_argument("--sample", help="JSON file with instances / managed / patch_states")
    src.add_argument("--region", help="query a live account in this Region")
    args = ap.parse_args()

    data = json.load(open(args.sample)) if args.sample else load_live(args.region)
    rows = check(data)
    width = max([len(r[1]) for r in rows] + [4])
    print(f"{'INSTANCE':<20} {'NAME':<{width}} {'VERDICT':<10} DETAIL")
    for iid, name, verdict, detail in sorted(rows, key=lambda r: ["UNMANAGED", "STALE", "UNPATCHED", "OK"].index(r[2])):
        print(f"{iid:<20} {name:<{width}} {verdict:<10} {detail}")
    bad = sum(1 for r in rows if r[2] != "OK")
    print(f"\n{len(rows)} running servers, {bad} need attention.")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
