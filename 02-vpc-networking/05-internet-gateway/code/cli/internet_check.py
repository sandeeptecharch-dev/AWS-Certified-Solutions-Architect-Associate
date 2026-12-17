#!/usr/bin/env python3
"""Check the 4 keys an EC2 instance needs to be reachable from the internet.

  1. An Internet Gateway is attached to its VPC
  2. Its subnet's route table has 0.0.0.0/0 -> igw-
  3. It has a public IPv4 (or Elastic IP)
  4. A security group allows the port from 0.0.0.0/0 (NACLs: checked for an inbound deny-all only)

Usage:
  python3 internet_check.py --instance-id i-0123456789abcdef0 [--port 80]

Needs boto3 and credentials (aws configure sso). Read-only and free.
"""
import argparse
import sys

import boto3


def ok(flag: bool, text: str) -> bool:
    print(("✅ " if flag else "❌ ") + text)
    return flag


def sg_allows(ec2, sg_ids, port):
    for sg in ec2.describe_security_groups(GroupIds=sg_ids)["SecurityGroups"]:
        for p in sg["IpPermissions"]:
            proto_all = p.get("IpProtocol") == "-1"
            in_range = p.get("IpProtocol") == "tcp" and p.get("FromPort", 0) <= port <= p.get("ToPort", -1)
            world = any(r.get("CidrIp") == "0.0.0.0/0" for r in p.get("IpRanges", []))
            if (proto_all or in_range) and world:
                return sg["GroupId"]
    return None


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--instance-id", required=True)
    ap.add_argument("--port", type=int, default=80)
    ap.add_argument("--region", default="ap-south-1")
    a = ap.parse_args()

    ec2 = boto3.client("ec2", region_name=a.region)
    inst = ec2.describe_instances(InstanceIds=[a.instance_id])["Reservations"][0]["Instances"][0]
    vpc_id, subnet_id = inst["VpcId"], inst["SubnetId"]
    print(f"{a.instance_id}  private {inst.get('PrivateIpAddress')}  subnet {subnet_id}  vpc {vpc_id}\n")

    # Key 1
    igws = ec2.describe_internet_gateways(Filters=[{"Name": "attachment.vpc-id", "Values": [vpc_id]}])["InternetGateways"]
    igw_id = igws[0]["InternetGatewayId"] if igws else None
    k1 = ok(bool(igw_id), f"Key 1  IGW attached: {igw_id or 'none'}")

    # Key 2 (explicit association, else the main route table)
    rts = ec2.describe_route_tables(Filters=[{"Name": "association.subnet-id", "Values": [subnet_id]}])["RouteTables"]
    if not rts:
        rts = ec2.describe_route_tables(Filters=[{"Name": "vpc-id", "Values": [vpc_id]},
                                                 {"Name": "association.main", "Values": ["true"]}])["RouteTables"]
    rt = rts[0]
    default = next((r for r in rt["Routes"] if r.get("DestinationCidrBlock") == "0.0.0.0/0"), {})
    target = default.get("GatewayId") or default.get("NatGatewayId") or "none"
    k2 = ok(target.startswith("igw-") and default.get("State") == "active",
            f"Key 2  {rt['RouteTableId']}: 0.0.0.0/0 -> {target}")

    # Key 3
    pub = inst.get("PublicIpAddress")
    k3 = ok(bool(pub), f"Key 3  public IPv4: {pub or 'none (assign one at launch or attach an Elastic IP)'}")

    # Key 4
    sg = sg_allows(ec2, [g["GroupId"] for g in inst["SecurityGroups"]], a.port)
    nacl = ec2.describe_network_acls(Filters=[{"Name": "association.subnet-id", "Values": [subnet_id]}])["NetworkAcls"]
    nacl_blocks = bool(nacl) and all(e["RuleAction"] == "deny" for e in nacl[0]["Entries"] if not e["Egress"])
    k4 = ok(bool(sg) and not nacl_blocks,
            f"Key 4  port {a.port} from 0.0.0.0/0: SG {sg or 'no matching rule'}" + ("; NACL denies all inbound" if nacl_blocks else ""))

    all_ok = k1 and k2 and k3 and k4
    print("\nReachable from the internet (if the app is listening). 🎉" if all_ok else "\nFix the ❌ key(s) above.")
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
