#!/usr/bin/env python3
"""Find overlapping CIDRs before you peer VPCs, add Transit Gateway, or connect a VPN.

Examples (free, local):
  python3 cidr_overlap.py 10.0.0.0/16 10.1.0.0/16 10.0.128.0/17 192.168.0.0/16
  python3 cidr_overlap.py --file cidrs.txt          # one "name cidr" or "cidr" per line

With AWS (read-only, free): list every VPC CIDR in the given Regions and check them.
  python3 cidr_overlap.py --from-aws ap-south-1 ap-southeast-1
"""
import argparse
import ipaddress
import itertools
import json
import subprocess
import sys


def from_aws(regions):
    items = []
    for region in regions:
        out = subprocess.run(
            ["aws", "ec2", "describe-vpcs", "--region", region,
             "--query", "Vpcs[].{id:VpcId,cidrs:CidrBlockAssociationSet[?CidrBlockState.State=='associated'].CidrBlock}",
             "--output", "json"],
            check=True, capture_output=True, text=True).stdout
        for vpc in json.loads(out):
            for c in vpc["cidrs"]:
                items.append((f"{region}/{vpc['id']}", c))
    return items


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("cidrs", nargs="*")
    p.add_argument("--file")
    p.add_argument("--from-aws", nargs="+", metavar="REGION")
    a = p.parse_args()

    items = [(c, c) for c in a.cidrs]
    if a.file:
        for line in open(a.file):
            parts = line.split()
            if parts and not parts[0].startswith("#"):
                items.append((parts[0], parts[-1]))
    if a.from_aws:
        items += from_aws(a.from_aws)
    if len(items) < 2:
        p.error("give at least two CIDRs")

    nets = [(name, ipaddress.ip_network(c, strict=False)) for name, c in items]
    clashes = 0
    for (n1, c1), (n2, c2) in itertools.combinations(nets, 2):
        if c1.overlaps(c2):
            clashes += 1
            kind = "identical" if c1 == c2 else "contains" if c2.subnet_of(c1) or c1.subnet_of(c2) else "overlaps"
            print(f"CLASH  {n1:<28} {str(c1):<18} {kind:<9} {n2:<28} {c2}")
    if clashes:
        print(f"\n{clashes} overlap(s): these networks cannot be peered or routed to each other.")
        sys.exit(1)
    print(f"OK: {len(nets)} CIDRs, no overlaps.")


if __name__ == "__main__":
    main()
