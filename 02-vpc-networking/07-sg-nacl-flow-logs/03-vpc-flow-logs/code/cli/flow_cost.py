#!/usr/bin/env python3
"""Estimate the monthly cost of VPC Flow Logs in ap-south-1 (Mumbai) for 4 common designs (lesson 2.7.3).
FREE: offline, no AWS calls.

Prices: AWS price list API (AmazonCloudWatch offer, ap-south-1), December 2026. Vended-log tiers per month:
  first 10 TB, next 20 TB, next 20 TB, over 50 TB. Check https://aws.amazon.com/cloudwatch/pricing/ before you trust it.

Usage:
  python3 flow_cost.py --gb 2048                    # 2 TB of flow logs per month
  python3 flow_cost.py --gb 2048 --reject-share 0.03 --retention-days 30 --parquet-ratio 0.15
How to find your GB/month: CloudWatch metric AWS/Logs IncomingBytes for the log group, or S3 Storage Lens on the bucket,
or Cost Explorer usage type APS3-VendedLog-Bytes / APS3-S3-Egress-Bytes.
"""
import argparse

TIER_GB = [10 * 1024, 20 * 1024, 20 * 1024, float("inf")]
CWL_STANDARD = [0.67, 0.335, 0.134, 0.067]      # $/GB ingested, CloudWatch Logs Standard class
CWL_IA = [0.335, 0.201, 0.101, 0.067]           # $/GB ingested, Essentials class (formerly Infrequent Access)
S3_DELIVERY = [0.335, 0.201, 0.101, 0.067]      # $/GB delivered to S3 (same for Firehose)
PARQUET = 0.058                                 # $/GB converted to Parquet
CWL_STORAGE = 0.03                              # $/GB-month (compressed archive) in CloudWatch Logs
S3_STANDARD = 0.025                             # $/GB-month S3 Standard, Mumbai (approx.)
INSIGHTS_SCAN = 0.0067                          # $/GB scanned by Logs Insights


def tiered(gb, prices):
    cost, left = 0.0, gb
    for size, price in zip(TIER_GB, prices):
        used = min(left, size)
        cost += used * price
        left -= used
        if left <= 0:
            break
    return cost


def estimate(gb, reject_share=0.03, retention_days=30, parquet_ratio=0.15, cwl_ratio=0.15, insights_gb=50):
    """Return {design: (monthly $, note)}. Storage = steady state for the retention period."""
    months = retention_days / 30
    rej = gb * reject_share
    return {
        "A. ALL -> CloudWatch Logs (Standard)": (
            tiered(gb, CWL_STANDARD) + gb * cwl_ratio * months * CWL_STORAGE + insights_gb * INSIGHTS_SCAN,
            "simple, but the most expensive"),
        "B. ALL -> CloudWatch Logs (Essentials, ex-IA)": (
            tiered(gb, CWL_IA) + gb * cwl_ratio * months * CWL_STORAGE + insights_gb * INSIGHTS_SCAN,
            "half price; NO metric filters, so no alarms"),
        "C. ALL -> S3 Parquet": (
            tiered(gb, S3_DELIVERY) + gb * PARQUET + gb * parquet_ratio * months * S3_STANDARD,
            "cheap storage, query with Athena (~$5/TB scanned)"),
        "D. ALL -> S3 Parquet + REJECT -> CloudWatch (ShopFast)": (
            tiered(gb, S3_DELIVERY) + gb * PARQUET + gb * parquet_ratio * months * S3_STANDARD
            + tiered(rej, CWL_STANDARD) + rej * cwl_ratio * months * CWL_STORAGE,
            f"alarms on rejects ({reject_share:.0%} of records) + cheap forensics"),
    }


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--gb", type=float, required=True, help="flow log volume per month in GB (uncompressed)")
    ap.add_argument("--reject-share", type=float, default=0.03, help="share of records that are REJECT (default 0.03)")
    ap.add_argument("--retention-days", type=int, default=30)
    ap.add_argument("--parquet-ratio", type=float, default=0.15, help="Parquet size / raw size (assumption)")
    a = ap.parse_args()
    print(f"VPC Flow Logs, {a.gb:,.0f} GB/month, Mumbai, retention {a.retention_days} days\n")
    rows = estimate(a.gb, a.reject_share, a.retention_days, a.parquet_ratio)
    cheapest = min(v[0] for v in rows.values())
    for name, (cost, note) in rows.items():
        star = "  ⭐ cheapest" if cost == cheapest else ""
        print(f"  {name:<56} ${cost:>10,.2f}/month   {note}{star}")
    print("\nAssumptions: storage = steady state for the retention period; CWL archive ~15% of raw size;"
          "\n50 GB/month of Logs Insights scans for A and B. Lifecycle to Glacier IR lowers C and D further.")


if __name__ == "__main__":
    main()
