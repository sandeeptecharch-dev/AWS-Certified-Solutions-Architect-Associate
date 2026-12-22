#!/usr/bin/env python3
"""config_report.py: AWS Config compliance in one screen, plus a monthly cost estimate.

Subcommands:
  report  Which rules fail, and which resources break them.
            python3 config_report.py report --sample sample-compliance.json
            python3 config_report.py report --region ap-south-1 [--prefix shopfast-]   (live, needs boto3)
  cost    Estimate the monthly Config bill (ap-south-1 prices, Dec 2026).
            python3 config_report.py cost --changes-per-day 4000 --rules 25 --resources 3000
"""
import argparse
import json
import sys

# ap-south-1 prices from the AWS Price List API (checked Dec 2026)
CI_CONTINUOUS = 0.003      # per configuration item recorded
CI_DAILY = 0.012           # per daily (periodic) configuration item
EVAL_TIERS = [(100_000, 0.001), (500_000, 0.0008), (float("inf"), 0.0005)]  # cumulative limits: first 100k, next 400k, then the rest


def load_live(region, prefix):
    import boto3  # only needed for live mode

    cfg = boto3.client("config", region_name=region)
    rules = []
    for page in cfg.get_paginator("describe_compliance_by_config_rule").paginate():
        for r in page["ComplianceByConfigRules"]:
            if not r["ConfigRuleName"].startswith(prefix):
                continue
            bad = []
            if r["Compliance"]["ComplianceType"] == "NON_COMPLIANT":
                pages = cfg.get_paginator("get_compliance_details_by_config_rule").paginate(
                    ConfigRuleName=r["ConfigRuleName"], ComplianceTypes=["NON_COMPLIANT"])
                for p in pages:
                    for e in p["EvaluationResults"]:
                        q = e["EvaluationResultIdentifier"]["EvaluationResultQualifier"]
                        bad.append({"resourceType": q["ResourceType"], "resourceId": q["ResourceId"],
                                    "annotation": e.get("Annotation", "")})
            rules.append({"rule": r["ConfigRuleName"], "compliance": r["Compliance"]["ComplianceType"],
                          "nonCompliant": bad})
    return {"rules": rules}


def report(data):
    rules = sorted(data["rules"], key=lambda r: (r["compliance"] != "NON_COMPLIANT", r["rule"]))
    failing = [r for r in rules if r["compliance"] == "NON_COMPLIANT"]
    for r in rules:
        icon = {"NON_COMPLIANT": "❌", "COMPLIANT": "✅"}.get(r["compliance"], "⏳")
        print(f"{icon} {r['rule']:<48} {r['compliance']}")
        for res in r.get("nonCompliant", []):
            note = f"  ({res['annotation']})" if res.get("annotation") else ""
            print(f"      - {res['resourceType']:<26} {res['resourceId']}{note}")
    total_bad = sum(len(r.get("nonCompliant", [])) for r in failing)
    print(f"\n{len(rules)} rules, {len(failing)} failing, {total_bad} non-compliant resources.")
    if failing:
        print("Next: who changed them? aws cloudtrail lookup-events "
              "--lookup-attributes AttributeKey=ResourceName,AttributeValue=<resourceId>")
    return 1 if failing else 0


def evaluation_cost(n):
    cost, left = 0.0, n
    prev = 0
    for limit, price in EVAL_TIERS:
        chunk = min(left, limit - prev)
        cost += chunk * price
        left -= chunk
        prev = limit
        if left <= 0:
            break
    return cost


def cost(args):
    days = 30
    cis = args.changes_per_day * days
    daily = args.daily_resources * days
    # Change-triggered rules evaluate each changed in-scope resource; periodic rules evaluate every
    # resource once per run. Rough model: every change hits ~(rules_per_resource) rules.
    evals = cis * args.rules_per_resource + args.periodic_rules * args.resources * days
    c_ci, c_daily, c_eval = cis * CI_CONTINUOUS, daily * CI_DAILY, evaluation_cost(evals)
    print(f"Configuration items (continuous): {cis:>12,} x ${CI_CONTINUOUS}  = ${c_ci:>10,.2f}")
    print(f"Configuration items (daily):      {daily:>12,} x ${CI_DAILY}  = ${c_daily:>10,.2f}")
    print(f"Rule evaluations (tiered):        {evals:>12,}            = ${c_eval:>10,.2f}")
    print(f"{'Estimated Config total / month':<46} ${c_ci + c_daily + c_eval:>10,.2f}")
    print("(+ S3 storage for history/snapshots, SSM Automation $0.002/step for remediations)")


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("report")
    src = r.add_mutually_exclusive_group(required=True)
    src.add_argument("--sample")
    src.add_argument("--region")
    r.add_argument("--prefix", default="", help="only rules whose name starts with this")
    c = sub.add_parser("cost")
    c.add_argument("--changes-per-day", type=int, required=True, help="resource changes recorded per day")
    c.add_argument("--daily-resources", type=int, default=0, help="resources recorded DAILY instead")
    c.add_argument("--resources", type=int, default=1000, help="resources in scope of periodic rules")
    c.add_argument("--rules-per-resource", type=int, default=3, help="change-triggered rules per change")
    c.add_argument("--periodic-rules", type=int, default=3, help="number of periodic (daily) rules")
    args = ap.parse_args()

    if args.cmd == "cost":
        cost(args)
        return 0
    data = json.load(open(args.sample)) if args.sample else load_live(args.region, args.prefix)
    return report(data)


if __name__ == "__main__":
    sys.exit(main())
