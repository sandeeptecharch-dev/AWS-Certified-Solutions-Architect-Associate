#!/usr/bin/env python3
"""Day 3 - How cheap is a standby car today? Spot price per Availability Zone.

City analogy: the standby car board at the rental garage. Prices differ by
neighbourhood (AZ) and change slowly with supply and demand. You can be asked
to hand the car back with a 2-minute warning.

Usage:
    python3 spot_prices.py                              # t3.micro, Linux, current Region
    python3 spot_prices.py --types m7i.large m7g.large c7i.large
    python3 spot_prices.py --types m7i.large --on-demand 0.1008
        (--on-demand = the On-Demand hourly price you looked up on the
         EC2 pricing page, to show the % saving)

Needs: boto3, ec2:DescribeSpotPriceHistory. Free, read-only, launches nothing.
"""
import argparse
from datetime import datetime, timedelta, timezone

import boto3


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--types", nargs="+", default=["t3.micro"])
    ap.add_argument("--region")
    ap.add_argument("--product", default="Linux/UNIX")
    ap.add_argument("--on-demand", type=float, help="On-Demand $/hour to compare against")
    args = ap.parse_args()

    ec2 = boto3.client("ec2", region_name=args.region)
    start = datetime.now(timezone.utc) - timedelta(hours=6)
    latest = {}
    pages = ec2.get_paginator("describe_spot_price_history").paginate(
        InstanceTypes=args.types, ProductDescriptions=[args.product], StartTime=start)
    for page in pages:
        for p in page["SpotPriceHistory"]:
            key = (p["InstanceType"], p["AvailabilityZone"])
            if key not in latest or p["Timestamp"] > latest[key]["Timestamp"]:
                latest[key] = p

    if not latest:
        print("No Spot prices found. Check the instance type exists in this Region.")
        return

    print(f"Region: {ec2.meta.region_name}   Product: {args.product}\n")
    print(f"{'TYPE':14} {'AZ':16} {'SPOT $/h':>9} {'SAVING':>8}")
    for (itype, az), p in sorted(latest.items(), key=lambda kv: (kv[0][0], float(kv[1]["SpotPrice"]))):
        price = float(p["SpotPrice"])
        saving = f"{(1 - price / args.on_demand) * 100:6.0f}%" if args.on_demand else "   -"
        print(f"{itype:14} {az:16} {price:9.4f} {saving:>8}")

    print("\nCheapest AZ is not always best: also check the interruption frequency in the")
    print("Spot Instance Advisor, and spread across several types and AZs (Spot Fleet).")


if __name__ == "__main__":
    main()
