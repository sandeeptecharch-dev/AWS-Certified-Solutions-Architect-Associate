#!/usr/bin/env python3
"""Read GuardDuty findings, connect them to Inspector findings, and estimate the bill.

  python3 guardduty_triage.py list --file sample-guardduty-findings.json
  python3 guardduty_triage.py correlate --file sample-guardduty-findings.json \\
      --inspector ../../../01-amazon-inspector/code/cli/sample-inspector-findings.json
  python3 guardduty_triage.py cost --events-m 140 --flow-dns-gb 900 --s3-events-m 600 --rds-vcpu 32

`list` reads the JSON of `aws guardduty get-findings --output json`. No AWS call, no cost.
"""
import argparse
import json

# First step per finding family. The first match wins.
FIRST_STEP = [
    ("AttackSequence:", "Open an incident now: several signals form one attack"),
    ("InstanceCredentialExfiltration", "Revoke the role's sessions, then isolate the instance"),
    ("CloudTrailLoggingDisabled", "Turn the trail back on, find who did it"),
    ("CryptoCurrency:EC2", "Isolate the instance, snapshot the disk"),
    ("Backdoor:EC2", "Isolate the instance, snapshot the disk"),
    ("SSHBruteForce", "Close port 22, use Session Manager"),
    ("PortProbe", "Close the port in the security group"),
    ("Policy:S3", "Turn S3 Block Public Access back on"),
    ("CredentialAccess:RDS", "Rotate the database password, check the source"),
]

# ap-south-1 (Mumbai), AWS Price List, checked 2026-12-22. (size of the tier, price per unit)
INF = float("inf")
TIERS = {
    "gb": [(500, 1.10), (2000, 0.55), (7500, 0.28), (INF, 0.17)],
    "s3_million": [(500, 1.00), (4500, 0.50), (INF, 0.25)],
    "eks_million": [(100, 2.21), (100, 1.11), (INF, 0.28)],
    "runtime_vcpu": [(500, 1.81), (4500, 0.91), (INF, 0.30)],
    "events_million": [(INF, 4.40)],
    "rds_vcpu": [(INF, 1.19)],
    "ebs_gb": [(INF, 0.04)],
}


def level(severity):
    if severity >= 9:
        return "CRITICAL"
    if severity >= 7:
        return "HIGH"
    return "MEDIUM" if severity >= 4 else "LOW"


def first_step(finding_type):
    return next((step for key, step in FIRST_STEP if key in finding_type), "Read the finding, find the owner")


def target(finding):
    res = finding.get("Resource", {})
    if res.get("InstanceDetails"):
        tags = {t["Key"]: t["Value"] for t in res["InstanceDetails"].get("Tags", [])}
        return tags.get("Name") or res["InstanceDetails"]["InstanceId"]
    if res.get("AccessKeyDetails"):
        return "identity " + res["AccessKeyDetails"].get("UserName", "?")
    return res.get("ResourceType", "?")


def is_sample(finding):
    return finding.get("Title", "").startswith("[SAMPLE]")


def load(path, key):
    with open(path, encoding="utf-8") as f:
        return json.load(f)[key]


def list_findings(args):
    findings = sorted(load(args.file, "Findings"), key=lambda f: -f["Severity"])
    for f in findings:
        mark = "  [SAMPLE]" if is_sample(f) else ""
        count = f.get("Service", {}).get("Count", 1)
        print(f"{level(f['Severity']):<9}{f['Severity']:>4}  {f['Type']}{mark}")
        print(f"{'':15}where: {target(f)}   seen: {count}x   last: {f['UpdatedAt'][:16]}Z")
        print(f"{'':15}first step: {first_step(f['Type'])}")
    urgent = sum(f["Severity"] >= 7 and not is_sample(f) for f in findings)
    print(f"\n{len(findings)} findings, {urgent} real ones need action now (severity >= 7)")


def correlate(args):
    """Same instance in both tools = an open door AND somebody inside."""
    doors = {}
    for f in load(args.inspector, "findings"):
        if f["status"] == "ACTIVE" and f["resources"][0]["type"] == "AWS_EC2_INSTANCE":
            doors.setdefault(f["resources"][0]["id"].split("/")[-1], []).append(f)
    hits = 0
    for f in load(args.file, "Findings"):
        iid = (f.get("Resource", {}).get("InstanceDetails") or {}).get("InstanceId")
        if f["Severity"] < 7 or iid not in doors:
            continue
        hits += 1
        print(f"{iid} ({target(f)})")
        print(f"  someone inside : {f['Type']} (severity {f['Severity']})")
        for d in sorted(doors[iid], key=lambda d: -d.get("inspectorScore", 0))[:3]:
            exploit = ", exploit known" if d.get("exploitAvailable") == "YES" else ""
            print(f"  open door      : {d['title']} ({d['severity']}{exploit}, open since {d['firstObservedAt'][:10]})")
        print("  do             : contain first, then rebuild from a patched image\n")
    print(f"{hits} active threat(s) on instances with known holes" if hits else "No instance appears in both lists")


def tiered(quantity, tiers):
    total = 0.0
    for size, price in tiers:
        used = min(quantity, size)
        total += used * price
        quantity -= used
        if quantity <= 0:
            break
    return total


def cost(args):
    rows = [
        ("CloudTrail management events (M)", args.events_m, "events_million"),
        ("VPC Flow + DNS logs (GB)", args.flow_dns_gb, "gb"),
        ("S3 Protection: data events (M)", args.s3_events_m, "s3_million"),
        ("EKS audit log events (M)", args.eks_events_m, "eks_million"),
        ("Runtime Monitoring (vCPU)", args.runtime_vcpu, "runtime_vcpu"),
        ("RDS Protection (vCPU)", args.rds_vcpu, "rds_vcpu"),
        ("Malware scan of EBS (GB)", args.ebs_gb, "ebs_gb"),
        ("Lambda Protection (GB)", args.lambda_gb, "gb"),
    ]
    total = 0.0
    for name, qty, key in rows:
        if qty:
            amount = tiered(qty, TIERS[key])
            total += amount
            print(f"{name:<36}{qty:>9,.0f}  ${amount:>10,.2f}")
    print(f"{'Total per month':<36}{'':>9}  ${total:>10,.2f}   (ap-south-1, prices of 2026-12-22)")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("list", help="findings by severity, with the first step for each")
    p.add_argument("--file", required=True, help="output of `aws guardduty get-findings --output json`")
    p.set_defaults(func=list_findings)
    p = sub.add_parser("correlate", help="instances that appear in both GuardDuty and Inspector")
    p.add_argument("--file", required=True)
    p.add_argument("--inspector", required=True, help="output of `aws inspector2 list-findings --output json`")
    p.set_defaults(func=correlate)
    p = sub.add_parser("cost", help="estimate the monthly bill")
    for flag in ("--events-m", "--flow-dns-gb", "--s3-events-m", "--eks-events-m",
                 "--runtime-vcpu", "--rds-vcpu", "--ebs-gb", "--lambda-gb"):
        p.add_argument(flag, type=float, default=0, help="monthly amount (-m = millions)")
    p.set_defaults(func=cost)
    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
