#!/usr/bin/env python3
"""Estimate monthly NAT cost for ShopFast-style designs (offline, FREE, no AWS calls).

Compares: one shared NAT, one NAT per AZ, regional NAT, and per-AZ NAT + S3/DynamoDB gateway endpoints.
Default prices are approximate ap-south-1 (Mumbai) list prices in USD. Always confirm on
https://aws.amazon.com/vpc/pricing/ before you quote a number to anyone.

Usage:  python3 nat_cost.py --azs 3 --gb 20000 --aws-share 0.7 --cross-az-share 0.66
"""
import argparse

HOURS = 730  # hours in an average month


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--azs", type=int, default=3, help="AZs with private workloads")
    p.add_argument("--gb", type=float, default=20000, help="GB/month through NAT today")
    p.add_argument("--aws-share", type=float, default=0.7,
                   help="share of that traffic going to S3/DynamoDB (can move to free gateway endpoints)")
    p.add_argument("--cross-az-share", type=float, default=None,
                   help="share of traffic that crosses AZs with ONE shared NAT (default: (azs-1)/azs)")
    p.add_argument("--nat-hour", type=float, default=0.056)
    p.add_argument("--nat-gb", type=float, default=0.056)
    p.add_argument("--eip-hour", type=float, default=0.005)
    p.add_argument("--cross-az-gb", type=float, default=0.02, help="$0.01/GB each way")
    a = p.parse_args()
    cross = a.cross_az_share if a.cross_az_share is not None else (a.azs - 1) / a.azs

    def cost(nats, gb, cross_share=0.0):
        hourly = nats * (a.nat_hour + a.eip_hour) * HOURS
        return hourly + gb * a.nat_gb + gb * cross_share * a.cross_az_gb

    rows = [
        ("1 shared NAT (not HA)", cost(1, a.gb, cross)),
        (f"{a.azs} NATs, one per AZ", cost(a.azs, a.gb)),
        (f"Regional NAT (~{a.azs} active AZs)", cost(a.azs, a.gb)),
        (f"{a.azs} NATs + S3/DynamoDB gateway endpoints", cost(a.azs, a.gb * (1 - a.aws_share))),
    ]
    print(f"Assumptions: {a.azs} AZs, {a.gb:,.0f} GB/month, {a.aws_share:.0%} to S3/DynamoDB, "
          f"NAT ${a.nat_hour}/h + ${a.nat_gb}/GB, EIP ${a.eip_hour}/h\n")
    print(f"{'Design':<45}{'USD / month':>14}")
    print("-" * 59)
    for name, usd in rows:
        print(f"{name:<45}{usd:>14,.2f}")
    print("\nNote: regional NAT is billed per active AZ, so the hourly part matches per-AZ zonal NATs.")
    # Expected with defaults:
    #   1 shared NAT (not HA)                          1,431.20
    #   3 NATs, one per AZ                             1,253.59
    #   Regional NAT (~3 active AZs)                   1,253.59
    #   3 NATs + S3/DynamoDB gateway endpoints           469.59


if __name__ == "__main__":
    main()
