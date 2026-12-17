#!/usr/bin/env python3
"""Audit VPC endpoints in one Region and flag the classic mistakes. READ-ONLY, FREE (Describe calls only).

Checks, per VPC:
  1. Private route tables WITHOUT the S3 / DynamoDB gateway endpoint (traffic pays NAT fees or has no path)
  2. A NAT gateway exists but no S3 gateway endpoint (the #1 NAT bill leak)
  3. Interface endpoints: AZ count, private DNS on/off, SG allows TCP 443, estimated hourly cost
  4. Endpoints that still use the default "full access" policy
  5. VPCs with interface endpoints but DNS hostnames/support turned off

Usage:  python3 endpoint_audit.py [--region ap-south-1] [--vpc vpc-0abc...]
Needs:  pip install boto3 ; credentials with ec2:Describe* (e.g. ReadOnlyAccess via aws configure sso)
"""
import argparse
import json

import boto3

VPCE_PER_AZ_HOUR = 0.013   # ap-south-1 list price, approx.
HOURS = 730


def is_full_access(policy_doc: str | None) -> bool:
    if not policy_doc:
        return True
    doc = json.loads(policy_doc)
    for st in doc.get("Statement", []):
        if st.get("Effect") == "Allow" and st.get("Action") in ("*", ["*"]) and st.get("Resource") in ("*", ["*"]) \
                and st.get("Principal") in ("*", {"AWS": "*"}) and not st.get("Condition"):
            return True
    return False


def sg_allows_443(ec2, sg_ids: list[str]) -> bool:
    if not sg_ids:
        return False
    for sg in ec2.describe_security_groups(GroupIds=sg_ids)["SecurityGroups"]:
        for perm in sg["IpPermissions"]:
            if perm.get("IpProtocol") == "-1":
                return True
            if perm.get("IpProtocol") == "tcp" and perm.get("FromPort", 0) <= 443 <= perm.get("ToPort", 0):
                return True
    return False


def audit_vpc(ec2, region: str, vpc_id: str) -> float:
    print(f"\n=== {vpc_id} ===")
    vpc_filter = [{"Name": "vpc-id", "Values": [vpc_id]}]
    eps = ec2.describe_vpc_endpoints(Filters=vpc_filter)["VpcEndpoints"]
    eps = [e for e in eps if e["State"] not in ("deleted", "deleting")]
    rts = ec2.describe_route_tables(Filters=vpc_filter)["RouteTables"]
    nats = [n for n in ec2.describe_nat_gateways(Filters=vpc_filter)["NatGateways"] if n["State"] == "available"]

    # Private route tables = no route to an Internet Gateway
    private_rts = [rt["RouteTableId"] for rt in rts
                   if not any(r.get("GatewayId", "").startswith("igw-") for r in rt["Routes"])]

    monthly = 0.0
    for svc in ("s3", "dynamodb"):
        name = f"com.amazonaws.{region}.{svc}"
        gws = [e for e in eps if e["ServiceName"] == name and e["VpcEndpointType"] == "Gateway"]
        covered = {rt for e in gws for rt in e.get("RouteTableIds", [])}
        missing = [rt for rt in private_rts if rt not in covered]
        if not gws:
            warn = " ⚠️  NAT exists: this traffic is paying NAT per-GB fees!" if nats and svc == "s3" else ""
            print(f"  ❌ No {svc} gateway endpoint (free).{warn}")
        elif missing:
            print(f"  ⚠️  {svc} gateway endpoint missing on private route tables: {', '.join(missing)}")
        else:
            print(f"  ✅ {svc} gateway endpoint on all {len(private_rts)} private route table(s)")
        for e in gws:
            if is_full_access(e.get("PolicyDocument")):
                print(f"     ℹ️  {e['VpcEndpointId']} uses the default full-access policy (consider limiting buckets/tables)")

    interface = [e for e in eps if e["VpcEndpointType"] == "Interface"]
    if interface:
        attrs = {a: ec2.describe_vpc_attribute(VpcId=vpc_id, Attribute=a)
                 for a in ("enableDnsSupport", "enableDnsHostnames")}
        dns_ok = attrs["enableDnsSupport"]["EnableDnsSupport"]["Value"] and \
            attrs["enableDnsHostnames"]["EnableDnsHostnames"]["Value"]
        if not dns_ok:
            print("  ❌ VPC DNS support/hostnames OFF: private DNS for interface endpoints will not work")
    for e in interface:
        azs = len(e.get("SubnetIds", []))
        cost = azs * VPCE_PER_AZ_HOUR * HOURS
        monthly += cost
        sg_ids = [g["GroupId"] for g in e.get("Groups", [])]
        flags = []
        if not e.get("PrivateDnsEnabled"):
            flags.append("private DNS OFF")
        if not sg_allows_443(ec2, sg_ids):
            flags.append("SG does not allow 443")
        if azs < 2:
            flags.append("1 AZ only (ok for dev, not prod)")
        svc = e["ServiceName"].split(".")[-1] if e["ServiceName"].startswith("com.amazonaws.") else e["ServiceName"]
        status = "⚠️ " + "; ".join(flags) if flags else "✅"
        print(f"  {svc:<16} {e['VpcEndpointId']}  AZs={azs}  ~${cost:,.2f}/month + data  {status}")
    return monthly


def main() -> None:
    p = argparse.ArgumentParser(description="Audit VPC endpoints (read-only)")
    p.add_argument("--region", default="ap-south-1")
    p.add_argument("--vpc", help="audit one VPC only")
    a = p.parse_args()
    ec2 = boto3.client("ec2", region_name=a.region)
    vpcs = [a.vpc] if a.vpc else [v["VpcId"] for v in ec2.describe_vpcs()["Vpcs"]]
    total = sum(audit_vpc(ec2, a.region, v) for v in vpcs)
    print(f"\n💰 Interface endpoints hourly cost in {a.region}: ~${total:,.2f}/month (before per-GB fees)")


if __name__ == "__main__":
    main()

# Expected (Lab 2 VPC after both endpoint scripts):
#   === vpc-0a1b... ===
#     ✅ s3 gateway endpoint on all 1 private route table(s)
#        ℹ️  vpce-0aa... uses the default full-access policy (consider limiting buckets/tables)
#     ❌ No dynamodb gateway endpoint (free).
#     ssm              vpce-0bb...  AZs=1  ~$9.49/month + data  ⚠️ 1 AZ only (ok for dev, not prod)
#     ssmmessages      vpce-0cc...  AZs=1  ~$9.49/month + data  ⚠️ 1 AZ only (ok for dev, not prod)
#     ec2messages      vpce-0dd...  AZs=1  ~$9.49/month + data  ⚠️ 1 AZ only (ok for dev, not prod)
#   💰 Interface endpoints hourly cost in ap-south-1: ~$28.47/month (before per-GB fees)
