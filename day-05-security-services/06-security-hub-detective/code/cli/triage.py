#!/usr/bin/env python3
"""Security Hub triage: which RESOURCE should we fix first?

Eight findings in a list look equal. This script groups findings by resource and asks
"how many different kinds of problem does this one resource have?" A resource with a
threat AND a weakness is urgent. This is a small, simplified version of what exposure
findings do in the paid Security Hub Essentials plan. The scoring is ours, not AWS's.

  python3 triage.py --sample sample-findings.json      # offline, no AWS account needed
  python3 triage.py --region ap-south-1                # live, read-only (GetFindings)
"""
import argparse
import json
from collections import defaultdict

VERDICTS = ["INVESTIGATE NOW", "INVESTIGATE TODAY", "FIX THIS WEEK", "PLAN", "BACKLOG"]
POINTS = {"CRITICAL": 40, "HIGH": 20, "MEDIUM": 8, "LOW": 2, "INFORMATIONAL": 0}


def source_of(finding):
    """Lab findings store their pretend source in ProductFields; real ones have ProductName."""
    return finding.get("ProductFields", {}).get("shopfast/source") or finding.get("ProductName", "Unknown")


def kind_of(finding):
    """threat = something is happening. vulnerability / misconfiguration = something could happen."""
    source = source_of(finding).lower()
    if "guardduty" in source:
        return "threat"
    if "inspector" in source or finding.get("Vulnerabilities"):
        return "vulnerability"
    if "macie" in source:
        return "sensitive data"
    return "misconfiguration"


def load_live(region):
    import boto3  # imported here so the offline mode needs no extra packages

    filters = {
        "RecordState": [{"Value": "ACTIVE", "Comparison": "EQUALS"}],
        "WorkflowStatus": [{"Value": "NEW", "Comparison": "EQUALS"}, {"Value": "NOTIFIED", "Comparison": "EQUALS"}],
    }
    pages = boto3.client("securityhub", region_name=region).get_paginator("get_findings").paginate(Filters=filters)
    return [finding for page in pages for finding in page["Findings"]]


def verdict(kinds, score):
    if "threat" in kinds and len(kinds) > 1:
        return "INVESTIGATE NOW"
    if "threat" in kinds:
        return "INVESTIGATE TODAY"
    if len(kinds) > 1 or score >= 40:
        return "FIX THIS WEEK"
    return "PLAN" if score >= 8 else "BACKLOG"


def rank(findings):
    by_resource = defaultdict(list)
    for finding in findings:
        if finding.get("RecordState") == "ARCHIVED" or finding.get("Workflow", {}).get("Status") in ("RESOLVED", "SUPPRESSED"):
            continue
        for resource in finding["Resources"]:
            by_resource[resource["Id"]].append(finding)

    rows = []
    for resource, items in by_resource.items():
        kinds = {kind_of(item) for item in items}
        # More kinds of problem on the same resource multiply the risk.
        score = sum(POINTS.get(item["Severity"]["Label"], 0) for item in items) * len(kinds)
        rows.append((verdict(kinds, score), score, resource, items))
    # Threats first, then the highest score.
    return sorted(rows, key=lambda row: (VERDICTS.index(row[0]), -row[1], row[2]))


def main():
    parser = argparse.ArgumentParser(description="Rank resources by combined Security Hub findings")
    parser.add_argument("--sample", help="JSON file with a Findings list (offline)")
    parser.add_argument("--region", default="ap-south-1")
    args = parser.parse_args()

    if args.sample:
        with open(args.sample, encoding="utf-8") as handle:
            findings = json.load(handle)["Findings"]
    else:
        findings = load_live(args.region)

    rows = rank(findings)
    print(f"{len(findings)} findings on {len(rows)} resources\n")
    for label, score, resource, items in rows:
        print(f"[{label}] score {score}  {resource.split(':')[-1]}")
        for item in items:
            print(f"    {item['Severity']['Label']:<9} {source_of(item):<18} {item['Title']}")
        print()


if __name__ == "__main__":
    main()
