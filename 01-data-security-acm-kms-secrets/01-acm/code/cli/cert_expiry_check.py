#!/usr/bin/env python3
"""Read-only ACM expiry audit for ShopFast.

Lists every certificate in one or more Regions with days left, type, renewal eligibility
and where it is used, and flags the risky ones:
  CRITICAL  expires in < 15 days
  HIGH      IMPORTED (ACM never renews) and < 45 days, or AMAZON_ISSUED below 45 days (renewal broken)
  MEDIUM    AMAZON_ISSUED but not in use (ACM may not renew it), or email validation
  INFO      everything else

Usage:
  python3 cert_expiry_check.py --region ap-south-1 --region us-east-1   # needs boto3 + read access
  python3 cert_expiry_check.py --sample sample-certs.json               # offline, no AWS needed
Exit code 2 if any CRITICAL/HIGH finding (handy in CI or a cron job).
"""
import argparse
import datetime as dt
import json
import sys


def days_left(not_after, now):
    if isinstance(not_after, str):
        not_after = dt.datetime.fromisoformat(not_after)
    return (not_after - now).days


def classify(c, now):
    left = days_left(c["NotAfter"], now)
    in_use = bool(c.get("InUseBy"))
    ctype = c.get("Type", "?")
    validation = {o.get("ValidationMethod") for o in c.get("DomainValidationOptions", [])}
    if left < 15:
        return "CRITICAL", left, "expires very soon"
    if ctype == "IMPORTED" and left < 45:
        return "HIGH", left, "imported: ACM will not renew it, re-import or replace"
    if ctype == "AMAZON_ISSUED" and left < 45:
        return "HIGH", left, "should already be renewing: check CNAME / in-use / CAA"
    if ctype == "AMAZON_ISSUED" and not in_use:
        return "MEDIUM", left, "not in use: renewal not guaranteed, delete if unused"
    if "EMAIL" in validation:
        return "MEDIUM", left, "email validation: someone must click at renewal, switch to DNS"
    return "INFO", left, "ok"


def from_aws(regions):
    import boto3  # imported here so --sample works without boto3

    for region in regions:
        acm = boto3.client("acm", region_name=region)
        for page in acm.get_paginator("list_certificates").paginate(
            Includes={"keyTypes": ["RSA_2048", "EC_prime256v1", "EC_secp384r1", "RSA_3072", "RSA_4096"]}
        ):
            for s in page["CertificateSummaryList"]:
                c = acm.describe_certificate(CertificateArn=s["CertificateArn"])["Certificate"]
                if "NotAfter" not in c:  # pending validation / failed requests have no dates
                    continue
                c["Region"] = region
                yield c


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--region", action="append", help="Region to scan (repeatable). Default ap-south-1 + us-east-1")
    ap.add_argument("--sample", help="JSON file with a list of describe-certificate 'Certificate' objects")
    ap.add_argument("--now", help="Pretend today is this ISO date (for repeatable sample runs)")
    a = ap.parse_args()

    now = dt.datetime.fromisoformat(a.now) if a.now else dt.datetime.now(dt.timezone.utc)
    if a.sample:
        certs = json.load(open(a.sample))
    else:
        certs = list(from_aws(a.region or ["ap-south-1", "us-east-1"]))

    rows = []
    for c in certs:
        sev, left, why = classify(c, now)
        rows.append((sev, left, c.get("Region", "-"), c["DomainName"], c.get("Type", "?"),
                     "yes" if c.get("InUseBy") else "no", why))
    order = {"CRITICAL": 0, "HIGH": 1, "MEDIUM": 2, "INFO": 3}
    rows.sort(key=lambda r: (order[r[0]], r[1]))

    print(f"{'SEVERITY':9} {'DAYS':>5} {'REGION':14} {'DOMAIN':28} {'TYPE':14} {'IN USE':6} WHY")
    for r in rows:
        print(f"{r[0]:9} {r[1]:>5} {r[2]:14} {r[3]:28} {r[4]:14} {r[5]:6} {r[6]}")
    bad = sum(1 for r in rows if r[0] in ("CRITICAL", "HIGH"))
    print(f"\n{len(rows)} certificates, {bad} need action now.")
    sys.exit(2 if bad else 0)


if __name__ == "__main__":
    main()
