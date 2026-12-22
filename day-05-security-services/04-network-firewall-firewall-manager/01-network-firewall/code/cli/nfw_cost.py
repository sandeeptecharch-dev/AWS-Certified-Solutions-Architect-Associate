#!/usr/bin/env python3
"""Compare three ways to put Network Firewall in front of many VPCs (Mumbai list prices, December 2026).

  python3 nfw_cost.py --vpcs 20 --azs 3 --gb 5000

Not included: spoke Transit Gateway attachments (you already pay for them), logs, tax.
Check https://aws.amazon.com/network-firewall/pricing/ before you quote these numbers.
"""
import argparse

HOURS = 730
ENDPOINT, SECONDARY, PER_GB = 0.395, 0.158, 0.065   # firewall
TGW_HOUR, TGW_GB = 0.07, 0.02                       # the firewall's own Transit Gateway attachment
THREAT_GB = 0.005                                   # active threat defense


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--vpcs", type=int, default=20)
    ap.add_argument("--azs", type=int, default=3)
    ap.add_argument("--gb", type=float, default=5000, help="GB inspected per month, all VPCs together")
    ap.add_argument("--threat-defense", action="store_true", help="add the active threat defense rule group")
    a = ap.parse_args()
    if a.vpcs < 1 or a.azs < 1 or a.gb < 0:
        ap.error("--vpcs and --azs must be at least 1, --gb cannot be negative")

    data = a.gb * (PER_GB + (THREAT_GB if a.threat_defense else 0))
    primary = a.azs * ENDPOINT * HOURS
    plans = [
        ("A. One firewall on the Transit Gateway", primary + TGW_HOUR * HOURS, data + a.gb * TGW_GB),
        ("B. One firewall, extra endpoint per VPC", primary + (a.vpcs - 1) * a.azs * SECONDARY * HOURS, data),
        ("C. A separate firewall in every VPC", a.vpcs * primary, data),
    ]
    print(f"{a.vpcs} VPCs, {a.azs} AZs, {a.gb:,.0f} GB/month in ap-south-1\n")
    print(f"{'DESIGN':<42}{'FIXED':>12}{'TRAFFIC':>12}{'TOTAL/MONTH':>14}")
    for name, fixed, traffic in plans:
        print(f"{name:<42}{'$' + format(fixed, ',.0f'):>12}{'$' + format(traffic, ',.0f'):>12}"
              f"{'$' + format(fixed + traffic, ',.0f'):>14}")
    print("\nFixed = you pay it even with zero traffic.")


if __name__ == "__main__":
    main()
