#!/usr/bin/env python3
"""Day 3 - Audit security groups: which guards let the whole city in?

City analogy: walk round the car park and check every guard's guest list.
A rule that lets "0.0.0.0/0" (everyone) in on SSH, RDP or a database port
is a guard who waves everybody through.

Flags inbound rules open to the internet (0.0.0.0/0 or ::/0):
  HIGH   on admin/database ports (22, 3389, 3306, 5432, 1433, 1521, 27017, 6379)
  HIGH   on all traffic / all ports
  INFO   on 80 and 443 (normal for a public web server)
  MEDIUM on any other port

Usage:
    python3 sg_audit.py                 # current Region
    python3 sg_audit.py --region eu-west-1
    python3 sg_audit.py --all-regions

Needs: boto3 and ec2:DescribeSecurityGroups, ec2:DescribeNetworkInterfaces
(any admin has them). Free and read-only.
"""
import argparse
from collections import Counter

import boto3

RISKY = {22: "SSH", 3389: "RDP", 3306: "MySQL", 5432: "PostgreSQL", 1433: "SQL Server",
         1521: "Oracle", 27017: "MongoDB", 6379: "Redis"}
WEB = {80: "HTTP", 443: "HTTPS"}
OPEN = {"0.0.0.0/0", "::/0"}


def open_sources(perm):
    cidrs = [r["CidrIp"] for r in perm.get("IpRanges", [])]
    cidrs += [r["CidrIpv6"] for r in perm.get("Ipv6Ranges", [])]
    return [c for c in cidrs if c in OPEN]


def classify(perm):
    proto = perm.get("IpProtocol")
    if proto == "-1":
        return "HIGH", "ALL traffic"
    lo, hi = perm.get("FromPort", 0), perm.get("ToPort", 65535)
    hits = [f"{p} {n}" for p, n in RISKY.items() if lo <= p <= hi]
    if hits:
        return "HIGH", ", ".join(hits)
    if lo == hi and lo in WEB:
        return "INFO", f"{lo} {WEB[lo]}"
    if hi - lo > 100:
        return "HIGH", f"wide range {lo}-{hi}"
    return "MEDIUM", f"{proto} {lo}-{hi}"


def audit(region):
    ec2 = boto3.client("ec2", region_name=region)
    in_use = Counter()
    for page in ec2.get_paginator("describe_network_interfaces").paginate():
        for eni in page["NetworkInterfaces"]:
            for g in eni.get("Groups", []):
                in_use[g["GroupId"]] += 1

    findings = []
    for page in ec2.get_paginator("describe_security_groups").paginate():
        for sg in page["SecurityGroups"]:
            for perm in sg.get("IpPermissions", []):
                srcs = open_sources(perm)
                if not srcs:
                    continue
                level, what = classify(perm)
                findings.append((level, region, sg["GroupId"], sg["GroupName"],
                                 what, ",".join(srcs), in_use[sg["GroupId"]]))
    return findings


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--region")
    ap.add_argument("--all-regions", action="store_true")
    args = ap.parse_args()

    session = boto3.session.Session()
    if args.all_regions:
        regions = [r["RegionName"] for r in
                   session.client("ec2").describe_regions()["Regions"]]
    else:
        regions = [args.region or session.region_name or "us-east-1"]

    order = {"HIGH": 0, "MEDIUM": 1, "INFO": 2}
    rows = sorted((f for r in regions for f in audit(r)), key=lambda f: order[f[0]])
    if not rows:
        print("No inbound rules open to the internet. Every guard checks the list. ✅")
        return
    print(f"{'LEVEL':7} {'REGION':15} {'GROUP ID':22} {'NAME':22} {'OPEN TO':12} {'ENIs':>4}  PORTS")
    for level, region, gid, name, what, src, used in rows:
        print(f"{level:7} {region:15} {gid:22} {name[:22]:22} {src:12} {used:>4}  {what}")
    high = sum(1 for r in rows if r[0] == "HIGH")
    print(f"\n{len(rows)} open rule(s), {high} HIGH.")
    if high:
        print("Fix HIGH ones: restrict the source to your IP, a security group, or use "
              "Session Manager / EC2 Instance Connect instead of opening 22/3389.")


if __name__ == "__main__":
    main()
