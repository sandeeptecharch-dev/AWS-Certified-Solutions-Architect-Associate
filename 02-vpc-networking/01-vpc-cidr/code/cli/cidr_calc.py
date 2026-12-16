#!/usr/bin/env python3
"""CIDR calculator with AWS rules built in. Runs locally, free, no AWS account needed.

Examples:
  python3 cidr_calc.py 192.168.0.0/16             # size, range, mask, AWS validity
  python3 cidr_calc.py 10.0.0.0/24 --aws-subnet   # show the 5 IPs AWS reserves + usable count
  python3 cidr_calc.py 10.0.0.0/16 --split 20     # carve a /16 into /20 subnets
"""
import argparse
import ipaddress

RFC1918 = [ipaddress.ip_network(n) for n in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")]
CGNAT = ipaddress.ip_network("100.64.0.0/10")  # allowed in AWS as a (secondary) VPC range


def describe(net: ipaddress.IPv4Network) -> None:
    print(f"CIDR            : {net}")
    print(f"Prefix length   : /{net.prefixlen}  ({net.prefixlen} network bits fixed, {32 - net.prefixlen} host bits free)")
    print(f"Subnet mask     : {net.netmask}")
    print(f"Total addresses : {net.num_addresses:,}  (2^{32 - net.prefixlen})")
    print(f"Range           : {net.network_address}  ->  {net.broadcast_address}")
    private = any(net.subnet_of(r) for r in RFC1918)
    print(f"RFC 1918 private: {'yes' if private else 'no'}"
          + ("  (100.64.0.0/10 shared space: allowed in AWS)" if net.subnet_of(CGNAT) else ""))
    if 16 <= net.prefixlen <= 28:
        print("AWS VPC/subnet  : valid size (/16 to /28)")
    else:
        print("AWS VPC/subnet  : NOT allowed (AWS accepts /16 to /28 only)")


def aws_subnet(net: ipaddress.IPv4Network) -> None:
    a = list(net)  # fine for /16../28
    reserved = [
        (a[0], "network address"),
        (a[1], "VPC router"),
        (a[2], "Amazon DNS (Route 53 Resolver)"),
        (a[3], "reserved for future use"),
        (a[-1], "broadcast (AWS doesn't support broadcast, still reserved)"),
    ]
    print("\nAWS reserves 5 IPs in every subnet:")
    for ip, why in reserved:
        print(f"  {str(ip):<16} {why}")
    print(f"Usable IPs      : {net.num_addresses - 5:,}  ({a[4]} -> {a[-2]})")


def split(net: ipaddress.IPv4Network, new_prefix: int) -> None:
    subs = list(net.subnets(new_prefix=new_prefix))
    print(f"\n{net} split into /{new_prefix}: {len(subs)} subnets of {subs[0].num_addresses:,} IPs "
          f"({subs[0].num_addresses - 5:,} usable in AWS)")
    show = subs if len(subs) <= 8 else subs[:5] + [None] + subs[-2:]
    for i, s in enumerate(show):
        if s is None:
            print("  ...")
            continue
        idx = subs.index(s)
        print(f"  #{idx:<4} {str(s):<18} {s.network_address} -> {s.broadcast_address}")


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("cidr", help="IPv4 CIDR, e.g. 192.168.0.0/16")
    p.add_argument("--aws-subnet", action="store_true", help="show AWS reserved IPs for this subnet")
    p.add_argument("--split", type=int, metavar="PREFIX", help="split into subnets of this prefix")
    args = p.parse_args()

    net = ipaddress.ip_network(args.cidr, strict=False)
    if str(net) != args.cidr:
        print(f"Note: {args.cidr} is not on a network boundary. The network is {net}: use that form in AWS\n")
    describe(net)
    if args.aws_subnet:
        aws_subnet(net)
    if args.split:
        split(net, args.split)


if __name__ == "__main__":
    main()
