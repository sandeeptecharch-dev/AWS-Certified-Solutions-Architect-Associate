#!/usr/bin/env python3
"""Day 2 - Audit the badge office with the IAM Credentials Report.

City analogy: once a year the badge office prints a list of every ID card
it has issued, and an inspector circles the risky ones.

Flags:
  - root user without MFA, or with access keys
  - console users without MFA
  - access keys older than --max-age days (default 90)
  - access keys never used, or not used in --max-age days

Usage:
    python3 iam_audit.py
    python3 iam_audit.py --max-age 30 --save report.csv

Needs: boto3 and iam:GenerateCredentialReport + iam:GetCredentialReport
(any admin has them). Free and read-only.
"""
import argparse
import csv
import io
import time
from datetime import datetime, timezone

import boto3


def parse_date(value):
    if value in ("N/A", "no_information", "not_supported", "", None):
        return None
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def get_report(iam):
    while iam.generate_credential_report()["State"] != "COMPLETE":
        time.sleep(2)
    return iam.get_credential_report()["Content"].decode("utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--max-age", type=int, default=90)
    parser.add_argument("--save", help="also save the raw CSV to this file")
    args = parser.parse_args()

    iam = boto3.client("iam")
    raw = get_report(iam)
    if args.save:
        with open(args.save, "w") as fh:
            fh.write(raw)
        print(f"Saved raw report to {args.save}\n")

    now = datetime.now(timezone.utc)
    rows = list(csv.DictReader(io.StringIO(raw)))
    print(f"{'USER':<28} {'CONSOLE':<8} {'MFA':<5} {'KEYS':<5} FINDINGS")
    print("-" * 80)
    total = 0
    for row in rows:
        user = row["user"]
        is_root = user == "<root_account>"
        console = row["password_enabled"] == "true" or is_root
        mfa = row["mfa_active"] == "true"
        findings = []

        if console and not mfa:
            findings.append("NO MFA")

        keys = 0
        for n in ("1", "2"):
            if row[f"access_key_{n}_active"] != "true":
                continue
            keys += 1
            if is_root:
                findings.append(f"ROOT HAS ACCESS KEY {n}")
            rotated = parse_date(row[f"access_key_{n}_last_rotated"])
            used = parse_date(row[f"access_key_{n}_last_used_date"])
            if rotated and (now - rotated).days > args.max_age:
                findings.append(f"key{n} {(now - rotated).days}d old")
            if used is None:
                findings.append(f"key{n} never used")
            elif (now - used).days > args.max_age:
                findings.append(f"key{n} unused {(now - used).days}d")

        total += len(findings)
        print(f"{user:<28} {('yes' if console else 'no'):<8} "
              f"{('yes' if mfa else 'NO'):<5} {keys:<5} "
              f"{', '.join(findings) or 'ok'}")

    print("-" * 80)
    print(f"{len(rows)} identities checked, {total} finding(s).")
    if total:
        print("Fix tip: turn on MFA, delete unused keys, and prefer roles over keys.")


if __name__ == "__main__":
    main()
