#!/usr/bin/env python3
"""Multipart upload calculator for S3 (offline, no AWS calls).

Given a file size, prints a valid part size and part count, and warns about S3 limits:
  - single PUT max 5 GiB (AWS writes "5 GB"); multipart recommended above 100 MB
  - max 10,000 parts; each part 5 MiB to 5 GiB (last part may be smaller)
  - max object size "50 TB" (since December 2025) = 10,000 x 5 GiB = 48.8 TiB

Usage:
  python3 multipart_calc.py 30GB
  python3 multipart_calc.py 2.5TB --part-size 64MB
  python3 multipart_calc.py selftest
"""
import math
import re
import sys

KiB, MiB, GiB, TiB = 1024, 1024**2, 1024**3, 1024**4
MIN_PART, MAX_PART, MAX_PARTS = 5 * MiB, 5 * GiB, 10_000
MAX_OBJECT = MAX_PARTS * MAX_PART   # AWS says "50 TB" (decimal) = 48.8 TiB (binary)
SINGLE_PUT_MAX = 5 * GiB
RECOMMEND_MULTIPART = 100 * MiB
UNITS = {"B": 1, "KB": KiB, "MB": MiB, "GB": GiB, "TB": TiB}


def parse_size(text):
    m = re.fullmatch(r"\s*([\d.]+)\s*([KMGT]?B)\s*", text.upper())
    if not m:
        raise ValueError(f"cannot read size '{text}', use e.g. 750MB, 30GB, 2TB")
    return int(float(m.group(1)) * UNITS[m.group(2)])


def human(n):
    for unit in ("TB", "GB", "MB", "KB"):
        if n >= UNITS[unit]:
            return f"{n / UNITS[unit]:.2f} {unit}"
    return f"{n} B"


def plan(size, part_size=None):
    """Return (part_size, part_count, notes). Raises ValueError for impossible uploads."""
    if size > MAX_OBJECT:
        raise ValueError(f"{human(size)} (binary units) is above the 48.8 TiB ('50 TB') object limit: split the data into several objects")
    notes = []
    if size <= SINGLE_PUT_MAX and size < RECOMMEND_MULTIPART and part_size is None:
        notes.append("small file: a single PUT is fine (aws s3 cp still uses multipart above 8 MB by default)")
    if part_size is None:
        # Start at 8 MiB (the CLI default) and double until we fit in 10,000 parts.
        part_size = 8 * MiB
        while math.ceil(size / part_size) > MAX_PARTS:
            part_size = min(part_size * 2, MAX_PART)
            if part_size == MAX_PART:
                break
    if part_size < MIN_PART or part_size > MAX_PART:
        raise ValueError(f"part size {human(part_size)} must be between 5 MB and 5 GB")
    count = max(1, math.ceil(size / part_size))
    if count > MAX_PARTS:
        raise ValueError(f"{count} parts is above 10,000: use a bigger part size (at least {human(math.ceil(size / MAX_PARTS))})")
    if size > SINGLE_PUT_MAX:
        notes.append("above 5 GB: multipart upload is REQUIRED")
    elif size >= RECOMMEND_MULTIPART:
        notes.append("above 100 MB: multipart recommended (parallel parts, retry one part not the file)")
    return part_size, count, notes


def selftest():
    assert plan(parse_size("40MB"))[:2] == (8 * MiB, 5)
    assert plan(parse_size("30GB"))[1] == 3840
    ps, n, _ = plan(parse_size("2TB"))
    assert n <= MAX_PARTS and ps == 256 * MiB, (ps, n)
    ps, n, _ = plan(parse_size("48TB"))
    assert n <= MAX_PARTS and ps == MAX_PART, (ps, n)
    for bad in ("50TB", "51TB"):
        try:
            plan(parse_size(bad))
            raise AssertionError("should fail")
        except ValueError:
            pass
    try:
        plan(parse_size("100GB"), part_size=parse_size("5MB"))
        raise AssertionError("should fail: too many parts")
    except ValueError:
        pass
    print("selftest OK")


def main(argv):
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__)
        return 0
    if argv[0] == "selftest":
        selftest()
        return 0
    size = parse_size(argv[0])
    part = parse_size(argv[2]) if len(argv) >= 3 and argv[1] == "--part-size" else None
    try:
        ps, n, notes = plan(size, part)
    except ValueError as e:
        print(f"❌ {e}")
        return 1
    print(f"File size : {human(size)}")
    print(f"Part size : {human(ps)}  →  {n} parts (max 10,000)")
    for note in notes:
        print(f"Note      : {note}")
    print(f"CLI       : aws configure set default.s3.multipart_chunksize {ps // MiB}MB")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
