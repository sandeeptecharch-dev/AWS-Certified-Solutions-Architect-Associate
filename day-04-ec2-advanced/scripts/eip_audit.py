#!/usr/bin/env python3
"""Day 4 - Number plates in the drawer: find Elastic IPs you pay for but don't use.

City analogy: every personalised number plate costs a small fee per hour, bolted on a car
or lying in a drawer. A plate in the drawer is money for nothing.

Lists every Elastic IP in the Region (or all Regions), what it's attached to, and the
monthly cost of the ones doing nothing. Also counts all public IPv4 addresses on ENIs.

Usage:
    python3 eip_audit.py
    python3 eip_audit.py --all-regions
    python3 eip_audit.py --price 0.005     # USD per public IPv4 hour (check the VPC pricing page)

Needs: boto3, ec2:DescribeAddresses, ec2:DescribeNetworkInterfaces, ec2:DescribeRegions.
Free and read-only.
"""
import argparse

import boto3

HOURS = 730


def audit(region, price):
    ec2 = boto3.client("ec2", region_name=region)
    addrs = ec2.describe_addresses()["Addresses"]
    idle = 0
    for a in addrs:
        name = next((t["Value"] for t in a.get("Tags", []) if t["Key"] == "Name"), "")
        target = a.get("InstanceId") or a.get("NetworkInterfaceId")
        if target:
            print(f"  {region:<15} {a['PublicIp']:<16} {name:<14} on {target}")
        else:
            idle += 1
            print(f"  {region:<15} {a['PublicIp']:<16} {name:<14} IN THE DRAWER: ~${price * HOURS:.2f}/month, release it")
    public = 0
    for page in ec2.get_paginator("describe_network_interfaces").paginate():
        public += sum(1 for n in page["NetworkInterfaces"] if n.get("Association", {}).get("PublicIp"))
    return len(addrs), idle, public


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--region")
    ap.add_argument("--all-regions", action="store_true")
    ap.add_argument("--price", type=float, default=0.005)
    a = ap.parse_args()
    if a.all_regions:
        regions = [r["RegionName"] for r in boto3.client("ec2").describe_regions()["Regions"]]
    else:
        regions = [a.region or boto3.session.Session().region_name]
    tot = idle = pub = 0
    for r in regions:
        t, i, p = audit(r, a.price)
        tot, idle, pub = tot + t, idle + i, pub + p
    print(f"\nElastic IPs: {tot} ({idle} unattached, ~${idle * a.price * HOURS:.2f}/month wasted)")
    print(f"Public IPv4 addresses in use on network interfaces: {pub} (~${pub * a.price * HOURS:.2f}/month)")
    print("Release an idle plate: aws ec2 release-address --allocation-id eipalloc-...")


if __name__ == "__main__":
    main()
