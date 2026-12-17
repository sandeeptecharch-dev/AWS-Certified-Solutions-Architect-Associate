#!/usr/bin/env python3
"""Audit VPC peering in one Region and flag the classic mistakes. READ-ONLY, FREE (Describe calls only).

Checks:
  1. Active peerings with a route on only ONE side (or none): replies get lost
  2. Peerings stuck in pending-acceptance (they expire after 7 days) or failed (often overlapping CIDRs)
  3. Pairs of VPCs whose CIDRs overlap (they can never be peered; plan from lesson 2.1)
  4. Full-mesh pressure: VPCs with many peerings (time to look at Transit Gateway)

Usage:  python3 peering_audit.py [--region ap-south-1] [--mesh-warn 5]
Needs:  pip install boto3 ; credentials with ec2:Describe* (e.g. ReadOnlyAccess via aws configure sso)
"""
import argparse
import ipaddress
from collections import Counter
from itertools import combinations

import boto3


def vpc_cidrs(vpc: dict) -> list[ipaddress.IPv4Network]:
    """All associated IPv4 CIDRs of a VPC (primary + secondary)."""
    return [ipaddress.ip_network(a["CidrBlock"]) for a in vpc.get("CidrBlockAssociationSet", [])
            if a["CidrBlockState"]["State"] == "associated"]


def routes_to_pcx(ec2, vpc_id: str, pcx_id: str) -> list[str]:
    """Destination CIDRs in this VPC's route tables that point at the peering."""
    found = []
    pages = ec2.get_paginator("describe_route_tables").paginate(Filters=[{"Name": "vpc-id", "Values": [vpc_id]}])
    for page in pages:
        for rt in page["RouteTables"]:
            for r in rt["Routes"]:
                if r.get("VpcPeeringConnectionId") == pcx_id:
                    found.append(f'{rt["RouteTableId"]}:{r.get("DestinationCidrBlock", "?")}')
    return found


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--region", default="ap-south-1")
    ap.add_argument("--mesh-warn", type=int, default=5, help="warn when a VPC has at least this many peerings")
    args = ap.parse_args()
    ec2 = boto3.client("ec2", region_name=args.region)

    vpcs = {v["VpcId"]: v for p in ec2.get_paginator("describe_vpcs").paginate() for v in p["Vpcs"]}
    pcxs = [c for p in ec2.get_paginator("describe_vpc_peering_connections").paginate()
            for c in p["VpcPeeringConnections"]]
    issues = 0
    per_vpc = Counter()

    print(f"== Peering connections in {args.region}: {len(pcxs)}")
    for c in pcxs:
        pid, status = c["VpcPeeringConnectionId"], c["Status"]["Code"]
        req, acc = c["RequesterVpcInfo"], c["AccepterVpcInfo"]
        label = f'{pid} {req.get("VpcId")} ({req.get("CidrBlock")}) <-> {acc.get("VpcId")} ({acc.get("CidrBlock")})'
        if status in ("pending-acceptance", "failed", "rejected", "expired"):
            print(f"  ⚠️  {label}: status {status} - {c['Status'].get('Message', '')}")
            issues += status in ("pending-acceptance", "failed")
            continue
        if status != "active":
            continue
        per_vpc[req["VpcId"]] += 1
        per_vpc[acc["VpcId"]] += 1
        sides = {}
        for info in (req, acc):
            # Only check sides that live in this account + Region (cross-account sides can't be read here)
            if info["VpcId"] in vpcs:
                sides[info["VpcId"]] = routes_to_pcx(ec2, info["VpcId"], pid)
        missing = [v for v, r in sides.items() if not r]
        if missing:
            issues += 1
            print(f"  ❌ {label}: NO route to the peering in {', '.join(missing)} (traffic one-way or none)")
        else:
            print(f"  ✅ {label}: routes on {len(sides)} side(s)")

    print("\n== Overlapping CIDRs (these VPC pairs can never be peered)")
    overlap = 0
    for (a, va), (b, vb) in combinations(vpcs.items(), 2):
        for na in vpc_cidrs(va):
            for nb in vpc_cidrs(vb):
                if na.overlaps(nb):
                    overlap += 1
                    print(f"  ⚠️  {a} {na}  overlaps  {b} {nb}")
    if not overlap:
        print("  ✅ none")

    print("\n== Mesh pressure")
    busy = [(v, n) for v, n in per_vpc.items() if n >= args.mesh_warn]
    for v, n in busy:
        print(f"  ⚠️  {v} has {n} active peerings. Consider a Transit Gateway (2.9.2).")
    if not busy:
        print(f"  ✅ no VPC has {args.mesh_warn}+ peerings")
    n = len(vpcs)
    print(f"  ℹ️  Full mesh for {n} VPCs would need {n * (n - 1) // 2} peerings; a TGW needs {n} attachments.")

    print(f"\nSummary: {issues} peering issue(s), {overlap} overlapping CIDR pair(s).")


if __name__ == "__main__":
    main()
