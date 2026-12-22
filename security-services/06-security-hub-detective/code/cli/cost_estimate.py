#!/usr/bin/env python3
"""Monthly cost estimate for Security Hub and Detective in ap-south-1 (Mumbai).

Prices come from the public AWS price list, checked 22 Dec 2026. One account, one Region,
after the 30-day trials. GuardDuty, Inspector (without Essentials) and AWS Config are extra.

  python3 cost_estimate.py --checks 250000 --findings 60000 --ec2 380 --images 220 --lambdas 60 --identities 500 --detective-gb 900
"""
import argparse

HOURS = 730  # average hours in a month
INFINITE = float("inf")

# (upper limit of the tier, price per unit)
CHECKS = [(100_000, 0.0010), (500_000, 0.0008), (INFINITE, 0.0005)]
INGESTION = [(10_000, 0.0), (INFINITE, 0.00003)]
DETECTIVE_GB = [(1_000, 2.50), (5_000, 1.25), (10_000, 0.63), (INFINITE, 0.31)]

EC2_HOUR = 0.0056944
IMAGE_HOUR = 0.0003164
LAMBDA_HOUR = 0.0004745
IDENTITY_MONTH = EC2_HOUR * HOURS / 125  # AWS counts 125 IAM users/roles as one EC2 unit


def tiered(quantity, tiers):
    cost, lower = 0.0, 0
    for upper, price in tiers:
        if quantity <= lower:
            break
        cost += (min(quantity, upper) - lower) * price
        lower = upper
    return cost


def main():
    parser = argparse.ArgumentParser(description="Estimate Security Hub and Detective cost (Mumbai)")
    parser.add_argument("--checks", type=int, default=0, help="CSPM security checks per month")
    parser.add_argument("--findings", type=int, default=0, help="findings ingested per month from other products")
    parser.add_argument("--ec2", type=int, default=0)
    parser.add_argument("--images", type=int, default=0, help="ECR container images")
    parser.add_argument("--lambdas", type=int, default=0)
    parser.add_argument("--identities", type=int, default=0, help="IAM users + roles")
    parser.add_argument("--detective-gb", type=float, default=0, help="GB analyzed per month")
    args = parser.parse_args()

    checks = tiered(args.checks, CHECKS)
    ingestion = tiered(args.findings, INGESTION)
    essentials = (args.ec2 * EC2_HOUR + args.images * IMAGE_HOUR + args.lambdas * LAMBDA_HOUR) * HOURS
    essentials += args.identities * IDENTITY_MONTH

    print("Security Hub: choose A or B (B already includes the CSPM checks)")
    print(f"  A. CSPM only, pay per check      ${checks + ingestion:>10,.2f}   (checks ${checks:,.2f} + ingestion ${ingestion:,.2f}, AWS Config extra)")
    print(f"  B. Essentials plan, per resource ${essentials:>10,.2f}   (also includes Inspector EC2 scanning and Config recording for CSPM)")
    print(f"Detective                          ${tiered(args.detective_gb, DETECTIVE_GB):>10,.2f}")


if __name__ == "__main__":
    main()
