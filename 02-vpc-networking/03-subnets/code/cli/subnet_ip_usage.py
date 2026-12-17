#!/usr/bin/env python3
"""Show how full each subnet is and warn above a threshold.

Usage:
  python3 subnet_ip_usage.py --vpc-id vpc-0a1b2c3d4e5f67890
  python3 subnet_ip_usage.py --tag-project shopfast-lab23 --warn 80

Needs: boto3 (pip install boto3) and credentials from `aws configure sso`.
Read-only and free: it only calls DescribeSubnets.
"""
import argparse
import ipaddress
import sys

import boto3

RESERVED = 5  # AWS keeps 5 IPs in every subnet


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--region", default="ap-south-1")
    p.add_argument("--vpc-id")
    p.add_argument("--tag-project")
    p.add_argument("--warn", type=int, default=80, help="warn when used %% is above this (default 80)")
    a = p.parse_args()

    filters = []
    if a.vpc_id:
        filters.append({"Name": "vpc-id", "Values": [a.vpc_id]})
    if a.tag_project:
        filters.append({"Name": "tag:Project", "Values": [a.tag_project]})

    ec2 = boto3.client("ec2", region_name=a.region)
    subnets = []
    for page in ec2.get_paginator("describe_subnets").paginate(Filters=filters):
        subnets.extend(page["Subnets"])

    hot = 0
    print(f"{'NAME':28} {'AZ':12} {'CIDR':16} {'FREE':>6} {'USABLE':>6} {'USED%':>6}")
    for s in sorted(subnets, key=lambda s: s["CidrBlock"]):
        name = next((t["Value"] for t in s.get("Tags", []) if t["Key"] == "Name"), s["SubnetId"])
        usable = ipaddress.ip_network(s["CidrBlock"]).num_addresses - RESERVED
        free = s["AvailableIpAddressCount"]
        used_pct = round(100 * (usable - free) / usable, 1)
        flag = "  ⚠️" if used_pct > a.warn else ""
        hot += bool(flag)
        print(f"{name:28} {s['AvailabilityZone']:12} {s['CidrBlock']:16} {free:>6} {usable:>6} {used_pct:>6}{flag}")

    if hot:
        print(f"\n{hot} subnet(s) above {a.warn}% used. Add bigger subnets before the next sale.")
    return 1 if hot else 0


if __name__ == "__main__":
    sys.exit(main())
