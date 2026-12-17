#!/usr/bin/env python3
"""Compare the monthly cost of sending AWS-service traffic through a NAT gateway,
an interface endpoint (PrivateLink) or a gateway endpoint (S3/DynamoDB only).

FREE: pure arithmetic, no AWS calls. Prices are ap-south-1 list prices (Dec 2026, approx.).
Always confirm on https://aws.amazon.com/privatelink/pricing/ and https://aws.amazon.com/vpc/pricing/

Usage:
  python3 endpoint_cost.py --gb 5000 --azs 3                 # 5 TB/month of ECR pulls, 3 AZs
  python3 endpoint_cost.py --gb 200 --azs 3 --service s3     # S3 traffic: gateway endpoint is free
  python3 endpoint_cost.py --breakeven --azs 3               # GB/month where an interface endpoint wins
"""
import argparse

HOURS = 730                 # hours in an average month
NAT_PER_GB = 0.056          # NAT gateway data processing, ap-south-1
VPCE_PER_AZ_HOUR = 0.013    # interface endpoint, per endpoint per AZ, ap-south-1
VPCE_PER_GB = 0.01          # interface endpoint data processing (first 1 PB)
GATEWAY_SERVICES = {"s3", "dynamodb"}


def costs(gb: float, azs: int, service: str) -> list[tuple[str, float, str]]:
    rows = [
        ("NAT gateway (data only, NAT already exists)", gb * NAT_PER_GB,
         "you also pay ~$41/month per NAT if it exists only for this"),
        ("Interface endpoint (PrivateLink)", azs * VPCE_PER_AZ_HOUR * HOURS + gb * VPCE_PER_GB,
         f"{azs} AZ x ${VPCE_PER_AZ_HOUR}/h + ${VPCE_PER_GB}/GB"),
    ]
    if service in GATEWAY_SERVICES:
        rows.append(("Gateway endpoint", 0.0, "free: S3 and DynamoDB only"))
    return rows


def breakeven(azs: int) -> float:
    """GB/month above which an interface endpoint is cheaper than NAT data charges."""
    return azs * VPCE_PER_AZ_HOUR * HOURS / (NAT_PER_GB - VPCE_PER_GB)


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--gb", type=float, default=1000, help="GB per month to this service (default 1000)")
    p.add_argument("--azs", type=int, default=3, help="AZs that need an endpoint ENI (default 3)")
    p.add_argument("--service", default="ecr.dkr", help="service name, e.g. s3, dynamodb, logs, ecr.dkr")
    p.add_argument("--breakeven", action="store_true", help="only print the break-even GB/month")
    a = p.parse_args()

    be = breakeven(a.azs)
    if a.breakeven:
        print(f"One interface endpoint in {a.azs} AZ(s) beats NAT data charges above {be:,.0f} GB/month.")
        return

    print(f"Service: {a.service} | traffic: {a.gb:,.0f} GB/month | AZs: {a.azs} | region: ap-south-1\n")
    rows = sorted(costs(a.gb, a.azs, a.service), key=lambda r: r[1])
    for name, usd, note in rows:
        print(f"  ${usd:>10,.2f}/month  {name:<46} ({note})")
    print(f"\n✅ Cheapest: {rows[0][0]}")
    print(f"ℹ️  Break-even for an interface endpoint here: {be:,.0f} GB/month")


if __name__ == "__main__":
    main()

# Expected: python3 endpoint_cost.py --gb 5000 --azs 3 --service ecr.dkr
#   Service: ecr.dkr | traffic: 5,000 GB/month | AZs: 3 | region: ap-south-1
#
#     $     78.47/month  Interface endpoint (PrivateLink)  (3 AZ x $0.013/h + $0.01/GB)
#     $    280.00/month  NAT gateway (data only, NAT already exists)  (...)
#
#   ✅ Cheapest: Interface endpoint (PrivateLink)
#   ℹ️  Break-even for an interface endpoint here: 619 GB/month
