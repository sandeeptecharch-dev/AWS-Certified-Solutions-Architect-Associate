#!/usr/bin/env python3
"""Read-only security group audit for one Region (lesson 2.7.1).

Flags, per security group:
  CRITICAL  risky port (SSH, RDP, databases, caches) or ALL traffic open to 0.0.0.0/0 or ::/0
  HIGH      default security group that still has rules (Security Hub EC2.2)
  MEDIUM    database/cache port open to a wide private CIDR instead of a security group
  LOW       rule without a description · security group not used by any ENI

Usage:  python3 sg_audit.py [--region ap-south-1] [--vpc-id vpc-...]
Needs:  boto3 and read-only EC2 permissions (ec2:DescribeSecurityGroups, ec2:DescribeNetworkInterfaces).
Cost:   free (Describe calls only).
"""
import argparse
import ipaddress
import sys

RISKY = {22: "SSH", 3389: "RDP", 3306: "MySQL", 5432: "PostgreSQL", 1433: "SQL Server",
         1521: "Oracle", 6379: "Redis", 11211: "Memcached", 27017: "MongoDB", 9200: "OpenSearch"}
DATA_PORTS = {3306, 5432, 1433, 1521, 6379, 11211, 27017}
WORLD = {"0.0.0.0/0", "::/0"}


def ports_in(perm):
    """Return the set of risky ports covered by one IpPermission (all ports if protocol is -1)."""
    if perm.get("IpProtocol") == "-1":
        return set(RISKY)
    lo, hi = perm.get("FromPort", 0), perm.get("ToPort", 65535)
    return {p for p in RISKY if lo <= p <= hi}


def audit(sgs, used_sg_ids):
    findings = []  # (severity, sg_id, sg_name, message)
    for sg in sgs:
        sid, name = sg["GroupId"], sg["GroupName"]
        if name == "default" and (sg.get("IpPermissions") or sg.get("IpPermissionsEgress")):
            findings.append(("HIGH", sid, name, "default SG has rules: remove them all and stop using it"))
        if sid not in used_sg_ids and name != "default":
            findings.append(("LOW", sid, name, "not attached to any ENI: delete it if unused"))
        for perm in sg.get("IpPermissions", []):
            cidrs = [r["CidrIp"] for r in perm.get("IpRanges", [])] + [r["CidrIpv6"] for r in perm.get("Ipv6Ranges", [])]
            descs = [r.get("Description") for key in ("IpRanges", "Ipv6Ranges", "UserIdGroupPairs", "PrefixListIds")
                     for r in perm.get(key, [])]
            covered = ports_in(perm)
            label = "ALL traffic" if perm.get("IpProtocol") == "-1" else f"{perm.get('IpProtocol')}/{perm.get('FromPort')}-{perm.get('ToPort')}"
            for c in cidrs:
                if c in WORLD and (covered or perm.get("IpProtocol") == "-1"):
                    names = ", ".join(sorted({RISKY[p] for p in covered})) or "all ports"
                    findings.append(("CRITICAL", sid, name, f"{label} open to {c} ({names})"))
                elif c not in WORLD and covered & DATA_PORTS:
                    net = ipaddress.ip_network(c, strict=False)
                    if net.version == 4 and net.prefixlen <= 16:
                        findings.append(("MEDIUM", sid, name,
                                         f"{label} open to wide range {c}: reference the app SG instead"))
            if any(not d for d in descs):
                findings.append(("LOW", sid, name, f"inbound rule {label} has no description"))
    order = {"CRITICAL": 0, "HIGH": 1, "MEDIUM": 2, "LOW": 3}
    return sorted(findings, key=lambda f: (order[f[0]], f[2]))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--region", default="ap-south-1")
    ap.add_argument("--vpc-id")
    args = ap.parse_args()
    import boto3  # imported here so --help works without boto3

    ec2 = boto3.client("ec2", region_name=args.region)
    filters = [{"Name": "vpc-id", "Values": [args.vpc_id]}] if args.vpc_id else []
    sgs = [sg for page in ec2.get_paginator("describe_security_groups").paginate(Filters=filters)
           for sg in page["SecurityGroups"]]
    used = {g["GroupId"] for page in ec2.get_paginator("describe_network_interfaces").paginate(Filters=filters)
            for eni in page["NetworkInterfaces"] for g in eni["Groups"]}
    findings = audit(sgs, used)
    print(f"Audited {len(sgs)} security groups in {args.region}{' / ' + args.vpc_id if args.vpc_id else ''}")
    if not findings:
        print("✅ No findings.")
        return 0
    icon = {"CRITICAL": "🔴", "HIGH": "🟠", "MEDIUM": "🟡", "LOW": "⚪"}
    for sev, sid, name, msg in findings:
        print(f"{icon[sev]} {sev:<8} {sid}  {name:<28} {msg}")
    return 1 if any(f[0] in ("CRITICAL", "HIGH") for f in findings) else 0


if __name__ == "__main__":
    sys.exit(main())
# Expected output (lab VPC after Lab 1, step 6 "bad rule"):
#   Audited 3 security groups in ap-south-1 / vpc-0abc...
#   🟡 MEDIUM   sg-0db...  shopfast-lab27-db-sg        tcp/5432-5432 open to wide range 10.0.0.0/16: reference the app SG instead
#   ⚪ LOW      sg-0de...  default                      ... (only if the default SG is unused)
