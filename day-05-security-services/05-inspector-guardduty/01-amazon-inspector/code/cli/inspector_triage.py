#!/usr/bin/env python3
"""Rank Amazon Inspector findings by real risk, and estimate the monthly bill.

  python3 inspector_triage.py rank --file sample-inspector-findings.json
  python3 inspector_triage.py cost --ec2 380 --lambdas 45 --pushes 900 --rescans 9000 --cicd 6000

`rank` reads the JSON of `aws inspector2 list-findings --output json`. No AWS call, no cost.

Why not just sort by severity? A Critical that is not running anywhere can wait.
A High on a running image with a public exploit cannot. The order used here:
  P1 now        Critical/High, exploit known (or EPSS >= 0.5), a fix exists, and it is running
  P2 this week  Critical/High, a fix exists, and it is running
  P3 plan       Critical/High, but no fix yet or not running
  P4 backlog    everything else
"""
import argparse
import json

# ap-south-1 (Mumbai), AWS Price List, checked 2026-12-22. Check again before you budget.
PRICE = {
    "ec2_agent_hour": 0.0021,
    "ec2_agentless_hour": 0.00289,
    "lambda_hour": 0.0005,
    "ecr_push": 0.11,
    "ecr_rescan": 0.01,
    "cicd_image": 0.03,
    "cis_check": 0.03,
}
HOURS = 720  # AWS uses a 720-hour month in its Inspector pricing examples


def is_running(finding):
    """ECR images say how many tasks/pods use them. EC2 and Lambda findings count as running."""
    res = finding["resources"][0]
    if res["type"] == "AWS_ECR_CONTAINER_IMAGE":
        return res["details"]["awsEcrContainerImage"].get("inUseCount", 0) > 0
    return True


def epss_score(finding):
    return (finding.get("epss") or {}).get("score", 0)


def priority(finding):
    exploit = finding.get("exploitAvailable") == "YES" or epss_score(finding) >= 0.5
    fix = finding.get("fixAvailable") in ("YES", "PARTIAL")
    serious = finding["severity"] in ("CRITICAL", "HIGH")
    if not serious:
        return 4
    if not (fix and is_running(finding)):
        return 3
    return 1 if exploit else 2


def short_resource(finding):
    res = finding["resources"][0]
    details = res.get("details", {})
    if "awsEcrContainerImage" in details:
        img = details["awsEcrContainerImage"]
        return f"{img['repositoryName']}:{(img.get('imageTags') or ['untagged'])[0]}"
    if "awsLambdaFunction" in details:
        return "lambda " + details["awsLambdaFunction"]["functionName"]
    return res.get("tags", {}).get("Name", res["id"])


def describe(finding):
    """Returns (vulnerability, how to fix it)."""
    pkg = finding.get("packageVulnerabilityDetails")
    if pkg:
        first = (pkg.get("vulnerablePackages") or [{}])[0]
        fixed = first.get("fixedInVersion")
        target = fixed if fixed and fixed != "NotAvailable" else "no fix yet"
        name = first.get("name", "?").split(":")[-1]
        return pkg["vulnerabilityId"], f"{name} {first.get('version', '?')} -> {target}"
    if finding["type"] == "NETWORK_REACHABILITY":
        port = finding["networkReachabilityDetails"]["openPortRange"]["begin"]
        return f"port {port} open", "tighten the security group"
    return "code issue", "see the finding"


def rank(args):
    with open(args.file, encoding="utf-8") as f:
        findings = [x for x in json.load(f)["findings"] if x["status"] == "ACTIVE"]
    findings.sort(key=lambda x: (priority(x), -epss_score(x), -x.get("inspectorScore", 0)))
    print(f"   {'SEVERITY':<14}{'SCORE':>5} {'EPSS':>5}  {'EXPLOIT':<8}{'ID':<16}{'RESOURCE':<35}FIX")
    for x in findings[: args.top]:
        vuln, fix = describe(x)
        score = f"{x['inspectorScore']:.1f}" if "inspectorScore" in x else "-"
        epss = f"{epss_score(x):.2f}" if x.get("epss") else "-"
        print(f"P{priority(x)} {x['severity']:<14}{score:>5} {epss:>5}  "
              f"{x.get('exploitAvailable', '-'):<8}{vuln:<16}{short_resource(x):<35}{fix}")
    n = {p: sum(priority(x) == p for x in findings) for p in (1, 2, 3, 4)}
    print(f"\n{len(findings)} active findings: P1 now {n[1]}, P2 this week {n[2]}, P3 plan {n[3]}, P4 backlog {n[4]}")


def cost(args):
    rows = [
        ("EC2 instances (agent-based)", args.ec2, PRICE["ec2_agent_hour"] * HOURS),
        ("EC2 instances (agentless)", args.ec2_agentless, PRICE["ec2_agentless_hour"] * HOURS),
        ("Lambda functions (standard)", args.lambdas, PRICE["lambda_hour"] * HOURS),
        ("ECR images pushed", args.pushes, PRICE["ecr_push"]),
        ("ECR re-scans", args.rescans, PRICE["ecr_rescan"]),
        ("CI/CD image scans", args.cicd, PRICE["cicd_image"]),
        ("CIS checks", args.cis, PRICE["cis_check"]),
    ]
    total = 0.0
    for name, qty, unit in rows:
        if qty:
            total += qty * unit
            print(f"{name:<30}{qty:>9,} x ${unit:<8.4f}= ${qty * unit:>10,.2f}")
    print(f"{'Total per month':<30}{'':>21}= ${total:>10,.2f}   (ap-south-1, prices of 2026-12-22)")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    r = sub.add_parser("rank", help="rank findings by real risk")
    r.add_argument("--file", required=True, help="output of `aws inspector2 list-findings --output json`")
    r.add_argument("--top", type=int, default=20)
    r.set_defaults(func=rank)
    c = sub.add_parser("cost", help="estimate the monthly bill")
    for flag, text in (("--ec2", "instances scanned with the SSM agent"),
                       ("--ec2-agentless", "instances scanned through snapshots"),
                       ("--lambdas", "functions used in the last 90 days"),
                       ("--pushes", "images pushed per month"),
                       ("--rescans", "automatic re-scans per month"),
                       ("--cicd", "image scans inside the pipeline per month"),
                       ("--cis", "instances x CIS assessments per month")):
        c.add_argument(flag, type=int, default=0, help=text)
    c.set_defaults(func=cost)
    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
