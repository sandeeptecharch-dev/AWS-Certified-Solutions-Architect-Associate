#!/usr/bin/env python3
"""Audit NAT gateway design in one VPC (read-only, FREE).

Checks a senior architect looks at in a review:
  1. NAT state, type (zonal/regional), AZ, public IPs
  2. Single point of failure: private subnets in several AZs sharing ONE zonal NAT
  3. Cross-AZ routing: a subnet in AZ-b routed to a NAT in AZ-a (extra $0.01/GB each way + AZ dependency)
  4. Zonal NAT sitting in a subnet with no route to an Internet Gateway (it can't get out)
  5. Missing free S3 / DynamoDB gateway endpoints (that traffic is paying NAT per-GB fees)
  6. Unattached Elastic IPs (billed $0.005/hour each)

Usage:  python3 nat_audit.py --vpc-id vpc-0a1b2c3d4e5f67890 [--region ap-south-1]
Needs:  boto3, and ec2:Describe* permissions only.
"""
import argparse
from collections import defaultdict

import boto3


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--vpc-id", required=True)
    p.add_argument("--region", default="ap-south-1")
    a = p.parse_args()
    ec2 = boto3.client("ec2", region_name=a.region)
    vpc_filter = [{"Name": "vpc-id", "Values": [a.vpc_id]}]

    subnets = {s["SubnetId"]: s for s in ec2.describe_subnets(Filters=vpc_filter)["Subnets"]}
    tables = ec2.describe_route_tables(Filters=vpc_filter)["RouteTables"]
    nats = ec2.describe_nat_gateways(Filters=vpc_filter + [{"Name": "state", "Values": ["available", "pending"]}])["NatGateways"]
    nat_by_id = {n["NatGatewayId"]: n for n in nats}
    main_rt = next((t for t in tables if any(x.get("Main") for x in t.get("Associations", []))), None)

    def table_for(subnet_id):
        for t in tables:
            if any(x.get("SubnetId") == subnet_id for x in t.get("Associations", [])):
                return t
        return main_rt  # unassociated subnets use the main route table

    def default_target(t):
        for r in (t or {}).get("Routes", []):
            if r.get("DestinationCidrBlock") == "0.0.0.0/0":
                return r.get("NatGatewayId") or r.get("GatewayId")
        return None

    def az_of_nat(n):
        if n.get("SubnetId") in subnets:
            return subnets[n["SubnetId"]]["AvailabilityZone"]
        return "regional"

    issues = 0
    print(f"🔎 NAT audit for {a.vpc_id} ({a.region})\n")
    if not nats:
        print("ℹ️  No NAT gateways in this VPC.")
    for n in nats:
        ips = ", ".join(x.get("PublicIp", "-") for x in n.get("NatGatewayAddresses", []))
        mode = n.get("AvailabilityMode", "zonal")
        print(f"  {n['NatGatewayId']}  state={n['State']}  mode={mode}  az={az_of_nat(n)}  "
              f"type={n.get('ConnectivityType', 'public')}  ips=[{ips}]")
        # Check 4: zonal public NAT must be in a subnet that routes to an IGW
        if n.get("SubnetId") in subnets and n.get("ConnectivityType", "public") == "public":
            tgt = default_target(table_for(n["SubnetId"])) or ""
            if not tgt.startswith("igw-"):
                issues += 1
                print(f"    ❌ Its subnet {n['SubnetId']} has no 0.0.0.0/0 → igw route. This NAT can't reach the internet.")

    # Checks 2 and 3: which private subnets use which NAT
    users = defaultdict(set)
    print("\n  Private subnets routed to a NAT:")
    for sid, s in subnets.items():
        tgt = default_target(table_for(sid))
        if tgt in nat_by_id:
            nat_az = az_of_nat(nat_by_id[tgt])
            users[tgt].add(s["AvailabilityZone"])
            flag = ""
            if nat_az not in ("regional", s["AvailabilityZone"]):
                issues += 1
                flag = f"  ❌ cross-AZ (subnet in {s['AvailabilityZone']}, NAT in {nat_az})"
            print(f"    {sid} {s['CidrBlock']:<16} {s['AvailabilityZone']} → {tgt}{flag}")
    for nat_id, azs in users.items():
        if az_of_nat(nat_by_id[nat_id]) != "regional" and len(azs) > 1:
            issues += 1
            print(f"  ❌ {nat_id} serves {len(azs)} AZs ({', '.join(sorted(azs))}): single point of failure. "
                  f"Use one NAT per AZ or a regional NAT.")

    # Check 5: gateway endpoints
    eps = ec2.describe_vpc_endpoints(Filters=vpc_filter + [{"Name": "vpc-endpoint-type", "Values": ["Gateway"]}])["VpcEndpoints"]
    have = {e["ServiceName"].split(".")[-1] for e in eps}
    for svc in ("s3", "dynamodb"):
        if svc not in have and nats:
            issues += 1
            print(f"  ⚠️  No {svc} gateway endpoint: {svc} traffic pays NAT per-GB fees. Gateway endpoints are free.")

    # Check 6: idle EIPs (account-wide in this Region)
    idle = [x for x in ec2.describe_addresses()["Addresses"] if "AssociationId" not in x]
    for x in idle:
        issues += 1
        print(f"  💰 Unattached Elastic IP {x['PublicIp']} ({x['AllocationId']}) is billed $0.005/hour. Release it.")

    print(f"\n{'✅ No issues found.' if issues == 0 else f'Found {issues} issue(s).'}")
    # Expected (lab 3 with nat_mode=single):
    #   ❌ nat-0a1b... serves 2 AZs (ap-south-1a, ap-south-1b): single point of failure ...
    #   10.0.32.0/20 ap-south-1b → nat-0a1b...  ❌ cross-AZ (subnet in ap-south-1b, NAT in ap-south-1a)


if __name__ == "__main__":
    main()
