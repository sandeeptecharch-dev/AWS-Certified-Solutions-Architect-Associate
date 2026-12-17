#!/usr/bin/env python3
"""For every subnet in a VPC, show which route table it uses and what that means.

  public   = 0.0.0.0/0 -> igw-   (in and out)
  private  = 0.0.0.0/0 -> nat-   (out only)
  isolated = no default route    (no internet)

Flags subnets that silently use the MAIN route table and any blackhole routes.

Usage:
  python3 route_audit.py --vpc-id vpc-0a1b2c3d4e5f67890
  python3 route_audit.py --tag-project shopfast-lab24

Needs boto3 and credentials (aws configure sso). Read-only and free.
"""
import argparse
import sys

import boto3


def classify(routes):
    for r in routes:
        if r.get("DestinationCidrBlock") == "0.0.0.0/0" and r.get("State") == "active":
            target = r.get("GatewayId") or r.get("NatGatewayId") or r.get("TransitGatewayId") or "?"
            if target.startswith("igw-"):
                return "public", target
            if target.startswith("nat-"):
                return "private", target
            return "other-default", target
    return "isolated", "-"


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--region", default="ap-south-1")
    g = p.add_mutually_exclusive_group(required=True)
    g.add_argument("--vpc-id")
    g.add_argument("--tag-project")
    a = p.parse_args()

    ec2 = boto3.client("ec2", region_name=a.region)
    if a.tag_project:
        vpcs = ec2.describe_vpcs(Filters=[{"Name": "tag:Project", "Values": [a.tag_project]}])["Vpcs"]
        vpc_ids = [v["VpcId"] for v in vpcs]
    else:
        vpc_ids = [a.vpc_id]

    problems = 0
    for vpc_id in vpc_ids:
        f = [{"Name": "vpc-id", "Values": [vpc_id]}]
        tables = ec2.describe_route_tables(Filters=f)["RouteTables"]
        subnets = ec2.describe_subnets(Filters=f)["Subnets"]

        main_rt = next(t for t in tables if any(x.get("Main") for x in t.get("Associations", [])))
        explicit = {x["SubnetId"]: t for t in tables for x in t.get("Associations", []) if x.get("SubnetId")}

        print(f"\nVPC {vpc_id}  (main route table {main_rt['RouteTableId']})")
        print(f"{'SUBNET':30} {'CIDR':16} {'ROUTE TABLE':24} {'ASSOC':8} {'TYPE':9} DEFAULT ROUTE")
        for s in sorted(subnets, key=lambda s: s["CidrBlock"]):
            name = next((t["Value"] for t in s.get("Tags", []) if t["Key"] == "Name"), s["SubnetId"])
            rt = explicit.get(s["SubnetId"], main_rt)
            assoc = "explicit" if s["SubnetId"] in explicit else "MAIN"
            kind, target = classify(rt["Routes"])
            warn = "  ⚠️ uses main table" if assoc == "MAIN" else ""
            problems += assoc == "MAIN"
            print(f"{name:30} {s['CidrBlock']:16} {rt['RouteTableId']:24} {assoc:8} {kind:9} {target}{warn}")

        for t in tables:
            for r in t["Routes"]:
                if r.get("State") == "blackhole":
                    problems += 1
                    dest = r.get("DestinationCidrBlock") or r.get("DestinationPrefixListId")
                    print(f"⚠️ blackhole route in {t['RouteTableId']}: {dest} (its target was deleted)")

        if any(r.get("DestinationCidrBlock") == "0.0.0.0/0" and str(r.get("GatewayId", "")).startswith("igw-")
               for r in main_rt["Routes"]):
            problems += 1
            print("⚠️ the MAIN route table has an Internet Gateway route: every forgotten subnet is public!")

    print(f"\n{problems} problem(s) found." if problems else "\nNo problems found. ✅")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
