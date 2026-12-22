#!/usr/bin/env python3
"""Firewall Manager helper: who is non-compliant, and what will this design cost?

  python3 fms_report.py report                                  # sample data, no AWS account
  python3 fms_report.py report --policy-id <POLICY_ID>          # live, read-only (needs boto3)
  python3 fms_report.py cost --policies 2 --firewall-vpcs 6 --azs 2 --accounts 40
"""
import argparse
import json
import pathlib

HERE = pathlib.Path(__file__).resolve().parent
HINTS = {
    "RESOURCE_VIOLATES_AUDIT_SECURITY_GROUP": "a rule breaks the audit policy: remove or narrow it",
    "MISSING_FIREWALL": "in scope, but no firewall: remediation is off, or it failed",
    "MISSING_FIREWALL_SUBNET_IN_AZ": "no free /28 in this AZ: check the allowed firewall subnet ranges",
    "INTERNET_TRAFFIC_NOT_INSPECTED": "a route bypasses the firewall: the VPC owner must fix the route table",
    "NETWORK_FIREWALL_POLICY_MODIFIED": "someone edited the managed firewall policy by hand",
    "UNEXPECTED_FIREWALL_ROUTES": "the firewall route table has extra routes",
}


def live(policy_id, region):
    import boto3  # imported here so that the sample mode needs nothing installed

    fms = boto3.client("fms", region_name=region)
    accounts, token = [], None
    while True:
        kwargs = {"PolicyId": policy_id, **({"NextToken": token} if token else {})}
        page = fms.list_compliance_status(**kwargs)
        accounts += [s["MemberAccount"] for s in page.get("PolicyComplianceStatusList", [])]
        token = page.get("NextToken")
        if not token:
            break
    return [fms.get_compliance_detail(PolicyId=policy_id, MemberAccount=a)["PolicyComplianceDetail"] for a in accounts]


def report(a):
    if a.policy_id:
        details = live(a.policy_id, a.region)
    else:
        details = json.loads((HERE / "sample-compliance.json").read_text())
    bad = 0
    for d in details:
        violators = d.get("Violators", [])
        issues = d.get("IssueInfoMap", {})
        print(f"{'❌' if violators else '✅'} account {d['MemberAccount']}: {len(violators)} violation(s)")
        for service, why in issues.items():
            print(f"     ⚠️  {service}: {why}")
        for v in violators:
            bad += 1
            reason = v.get("ViolationReason", "?")
            print(f"     {v.get('ResourceId', '?')}  {reason}\n        → {HINTS.get(reason, 'see the Firewall Manager console')}")
        if d.get("EvaluationLimitExceeded"):
            print("     ⚠️  more than 100 resources are non-compliant: this list is not complete")
    print(f"\n{len(details)} accounts, {bad} violations")
    if any(d.get("IssueInfoMap") for d in details):
        print("⚠️  '✅' next to a dependency problem is NOT a pass: Firewall Manager could not look.")


def cost(a):
    fee = 100 * a.policies * a.regions
    endpoints = a.firewall_vpcs * a.azs
    firewalls = endpoints * 0.395 * 730
    data = a.gb * 0.065
    print(f"Policy fee       {a.policies} policies x {a.regions} Region(s) x $100          ${fee:>9,.0f}")
    print(f"Firewall hours   {endpoints} endpoints x $0.395 x 730 h             ${firewalls:>9,.0f}")
    print(f"Firewall traffic {a.gb:,.0f} GB x $0.065                      ${data:>9,.0f}")
    print(f"TOTAL per month                                       ${fee + firewalls + data:>9,.0f}")
    print(f"Plus AWS Config in {a.accounts} accounts: $0.003 per recorded change, $0.001 per rule evaluation.")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("report")
    r.add_argument("--policy-id")
    r.add_argument("--region", default="ap-south-1")
    r.set_defaults(run=report)
    c = sub.add_parser("cost")
    c.add_argument("--policies", type=int, default=1)
    c.add_argument("--regions", type=int, default=1)
    c.add_argument("--accounts", type=int, default=40)
    c.add_argument("--firewall-vpcs", type=int, default=0, help="VPCs that get a firewall from the policy")
    c.add_argument("--azs", type=int, default=2)
    c.add_argument("--gb", type=float, default=0, help="GB inspected per month")
    c.set_defaults(run=cost)
    a = ap.parse_args()
    a.run(a)


if __name__ == "__main__":
    main()
