#!/usr/bin/env python3
"""Compare S3 storage classes for one workload (offline, Mumbai ap-south-1 prices, Dec 2026).

Counts storage, monthly reads (retrieval fees), monitoring fees, minimum billable size
(128 KB for IA / Glacier IR) and minimum storage duration. Ignores request fees (small)
and data transfer out (same for every class).

Usage:
  python3 s3_cost_calc.py --gb 2000 --objects 4000000 --reads-gb 20 --months 12
  python3 s3_cost_calc.py selftest
"""
import argparse
import sys

# $/GB-month, retrieval $/GB, min days, min billable KB, monitoring $/1k objects, note
CLASSES = {
    "STANDARD":            (0.025,  0.0,   0,   0,   0.0,    "ms, >= 3 AZs"),
    "INTELLIGENT_TIERING": (None,   0.0,   0,   0,   0.0025, "ms, auto tiers, no retrieval fee"),
    "STANDARD_IA":         (0.0138, 0.01,  30,  128, 0.0,    "ms, retrieval fee"),
    "ONEZONE_IA":          (0.011,  0.01,  30,  128, 0.0,    "ms, ONE AZ only"),
    "GLACIER_IR":          (0.005,  0.03,  90,  128, 0.0,    "ms, 90-day minimum"),
    "GLACIER":             (0.0045, 0.012, 90,  0,   0.0,    "restore 3-5 h (Standard tier)"),
    "DEEP_ARCHIVE":        (0.002,  0.024, 180, 0,   0.0,    "restore 12-48 h"),
}
IT_TIERS = (0.025, 0.0138, 0.005)  # frequent, infrequent (30 d), archive instant (90 d)


def monthly_cost(cls, gb, objects, reads_gb, months, cold_share=0.8):
    price, retr, min_days, min_kb, mon, _ = CLASSES[cls]
    avg_kb = gb * 1024 * 1024 / max(objects, 1)
    billable_gb = gb
    if min_kb and avg_kb < min_kb:
        billable_gb = objects * min_kb / 1024 / 1024   # each object billed as 128 KB
    if cls == "INTELLIGENT_TIERING":
        # Simple model: cold_share of the data is untouched; it sits 1 month frequent,
        # 2 months infrequent, then archive instant. Hot data stays frequent.
        total = 0.0
        for m in range(months):
            cold_price = IT_TIERS[0] if m < 1 else IT_TIERS[1] if m < 3 else IT_TIERS[2]
            total += gb * (cold_share * cold_price + (1 - cold_share) * IT_TIERS[0])
        monitored = objects if avg_kb >= 128 else 0
        total += monitored / 1000 * mon * months
        return total
    total = billable_gb * price * max(months, min_days / 30)
    total += reads_gb * retr * months
    return total


def table(gb, objects, reads_gb, months):
    rows = [(cls, monthly_cost(cls, gb, objects, reads_gb, months), CLASSES[cls][5]) for cls in CLASSES]
    return sorted(rows, key=lambda r: r[1])


def selftest():
    assert abs(monthly_cost("STANDARD", 2000, 4_000_000, 20, 12) - 600.0) < 0.01
    assert abs(monthly_cost("GLACIER_IR", 2000, 4_000_000, 20, 12) - 127.2) < 0.01
    # 1 million 4 KB objects in IA are billed as 128 KB each: more than Standard
    assert monthly_cost("STANDARD_IA", 3.8147, 1_000_000, 0, 1) > monthly_cost("STANDARD", 3.8147, 1_000_000, 0, 1)
    # Deep Archive: 1 month of storage is still billed as 180 days
    assert abs(monthly_cost("DEEP_ARCHIVE", 100, 1000, 0, 1) - 100 * 0.002 * 6) < 1e-9
    print("selftest OK")


def main(argv):
    if argv and argv[0] == "selftest":
        selftest()
        return 0
    p = argparse.ArgumentParser(description="Compare S3 storage classes (Mumbai prices).")
    p.add_argument("--gb", type=float, required=True, help="data stored, GB")
    p.add_argument("--objects", type=int, required=True, help="number of objects")
    p.add_argument("--reads-gb", type=float, default=0, help="GB read back per month")
    p.add_argument("--months", type=int, default=12, help="how long the data is kept")
    a = p.parse_args(argv)
    avg_kb = a.gb * 1024 * 1024 / max(a.objects, 1)
    print(f"Workload: {a.gb:,.0f} GB in {a.objects:,} objects (avg {avg_kb:,.0f} KB), "
          f"{a.reads_gb:,.0f} GB read/month, kept {a.months} months\n")
    print(f"{'Class':<22}{'Total $':>12}  Note")
    for cls, cost, note in table(a.gb, a.objects, a.reads_gb, a.months):
        print(f"{cls:<22}{cost:>12,.2f}  {note}")
    if avg_kb < 128:
        print("\n⚠️  Average object < 128 KB: IA and Glacier IR bill each object as 128 KB. Batch small files first.")
    print("⚠️  GLACIER and DEEP_ARCHIVE need a restore before reading. Fine for audit logs, not for invoices.")
    print("Prices: ap-south-1, AWS Price List API, Dec 2026. Request and transfer fees not included.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
