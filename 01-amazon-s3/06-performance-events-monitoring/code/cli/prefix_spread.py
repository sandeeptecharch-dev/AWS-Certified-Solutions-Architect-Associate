#!/usr/bin/env python3
"""Find hot S3 prefixes before a sale does (offline).

Reads a list of object keys (one per line), groups them by the first N path segments,
and estimates requests per second per prefix at your expected peak, assuming traffic
follows today's key distribution. Flags prefixes above S3's per-prefix baseline:
3,500 writes/s and 11,000 reads/s (S3 adds partitions over time; sudden spikes see 503 SlowDown).

Usage:
  python3 prefix_spread.py --keys keys.txt --depth 2 --peak-writes 8000 --peak-reads 30000
  python3 prefix_spread.py --sample --peak-writes 8000
  python3 prefix_spread.py selftest
"""
import argparse
import sys
from collections import Counter

WRITE_LIMIT, READ_LIMIT = 3500, 11000


def prefix_of(key, depth):
    parts = key.split("/")
    return "/".join(parts[:depth]) + "/" if len(parts) > depth else "/".join(parts[:-1]) + "/"


def analyse(keys, depth, peak_writes, peak_reads):
    counts = Counter(prefix_of(k, depth) for k in keys if k.strip())
    total = sum(counts.values()) or 1
    rows = []
    for p, n in counts.most_common():
        share = n / total
        w, r = peak_writes * share, peak_reads * share
        rows.append((p, n, share, w, r, w > WRITE_LIMIT or r > READ_LIMIT))
    return rows


def sample_keys():
    hot = [f"uploads/2026-12-20/{i:06d}.jpg" for i in range(900)]                    # date-first: ONE prefix
    spread = [f"uploads/S-{s}/2026-12-20/front.jpg" for s in range(100, 1100)]      # seller-first: many
    return hot + spread


def selftest():
    rows = analyse(sample_keys(), 2, 8000, 0)
    top = rows[0]
    assert top[0] == "uploads/2026-12-20/" and top[5] is True, top
    assert all(not r[5] for r in rows[1:]), "seller prefixes should be fine"
    assert prefix_of("a/b/c/d.jpg", 2) == "a/b/" and prefix_of("a/d.jpg", 3) == "a/"
    print("selftest OK")


def main(argv):
    if argv and argv[0] == "selftest":
        selftest()
        return 0
    p = argparse.ArgumentParser(description="Estimate per-prefix request rates at peak.")
    p.add_argument("--keys", help="file with one key per line")
    p.add_argument("--sample", action="store_true", help="use built-in sample keys")
    p.add_argument("--depth", type=int, default=2, help="path segments that form the prefix (default 2)")
    p.add_argument("--peak-writes", type=float, default=0, help="expected peak PUT/s for the whole bucket")
    p.add_argument("--peak-reads", type=float, default=0, help="expected peak GET/s for the whole bucket")
    a = p.parse_args(argv)
    keys = sample_keys() if a.sample or not a.keys else open(a.keys).read().split("\n")
    rows = analyse(keys, a.depth, a.peak_writes, a.peak_reads)
    print(f"{'prefix':<34}{'keys':>7}{'share':>8}{'PUT/s':>9}{'GET/s':>9}")
    for pfx, n, share, w, r, hot in rows[:15]:
        print(f"{pfx:<34}{n:>7}{share:>7.0%}{w:>9.0f}{r:>9.0f}  {'🔥 HOT' if hot else ''}")
    if len(rows) > 15:
        print(f"… {len(rows) - 15} more prefixes")
    hot = [r for r in rows if r[5]]
    if hot:
        print(f"\n⚠️  {len(hot)} prefix(es) above 3,500 PUT/s or 11,000 GET/s. Put a high-cardinality part "
              "(seller ID, order ID, short hash) EARLY in the key, e.g. uploads/S-778/2026-12-20/front.jpg")
    else:
        print("\n✅ No prefix above the per-prefix baseline at this peak.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
