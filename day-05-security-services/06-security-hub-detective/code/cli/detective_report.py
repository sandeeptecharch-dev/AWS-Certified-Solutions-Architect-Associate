#!/usr/bin/env python3
"""Turn a Detective investigation into a short, plain-English incident summary.

  python3 detective_report.py --sample sample-investigation.json                        # offline
  python3 detective_report.py --graph-arn <GRAPH_ARN> --investigation-id <ID>           # live, read-only
"""
import argparse
import json
from collections import defaultdict

HEADINGS = {
    "FLAGGED_IP_ADDRESS": "Known bad IP address",
    "IMPOSSIBLE_TRAVEL": "Impossible travel",
    "NEW_GEOLOCATION": "New location",
    "NEW_ASO": "New network owner (ASO = the organization that runs the IP range)",
    "NEW_USER_AGENT": "New client software",
    "TTP_OBSERVED": "Attacker behaviour (MITRE ATT&CK)",
    "RELATED_FINDING": "Related findings",
    "RELATED_FINDING_GROUP": "Related finding group",
}


def describe(kind, detail):
    """One readable line per indicator. Each indicator holds exactly one detail object."""
    data = next(iter(detail.values()), {})
    scope = "whole account" if data.get("IsNewForEntireAccount") else "this identity"
    if kind == "TTP_OBSERVED":
        return (f"{data.get('Tactic')}: {data.get('APIName')} "
                f"({data.get('APISuccessCount', 0)} worked, {data.get('APIFailureCount', 0)} failed) from {data.get('IpAddress')}")
    if kind == "IMPOSSIBLE_TRAVEL":
        return f"{data.get('StartingLocation')} to {data.get('EndingLocation')} in {data.get('HourlyTimeDelta')} hour(s)"
    if kind == "NEW_GEOLOCATION":
        return f"{data.get('Location')} ({data.get('IpAddress')}), new for {scope}"
    if kind == "NEW_ASO":
        return f"{data.get('Aso')}, new for {scope}"
    if kind == "NEW_USER_AGENT":
        return f"{data.get('UserAgent')}, new for {scope}"
    if kind == "RELATED_FINDING":
        return f"{data.get('Type')}"
    return ", ".join(f"{key}: {value}" for key, value in data.items())


def load_live(graph_arn, investigation_id):
    import boto3  # only needed for live mode

    # The Region is the 4th field of the graph ARN.
    client = boto3.client("detective", region_name=graph_arn.split(":")[3])
    query = {"GraphArn": graph_arn, "InvestigationId": investigation_id}
    investigation = client.get_investigation(**query)
    indicators, token = [], None
    while True:
        page = client.list_indicators(**query, **({"NextToken": token} if token else {}))
        indicators += page.get("Indicators", [])
        token = page.get("NextToken")
        if not token:
            return {"Investigation": investigation, "Indicators": indicators}


def main():
    parser = argparse.ArgumentParser(description="Summarise an Amazon Detective investigation")
    parser.add_argument("--sample", help="JSON file with Investigation and Indicators (offline)")
    parser.add_argument("--graph-arn")
    parser.add_argument("--investigation-id")
    args = parser.parse_args()

    if args.sample:
        with open(args.sample, encoding="utf-8") as handle:
            report = json.load(handle)
    elif args.graph_arn and args.investigation_id:
        report = load_live(args.graph_arn, args.investigation_id)
    else:
        parser.error("use --sample FILE, or --graph-arn and --investigation-id together")

    info = report["Investigation"]
    print(f"WHO      {info['EntityArn']}")
    print(f"WINDOW   {info['ScopeStartTime']} to {info['ScopeEndTime']} (UTC)")
    print(f"RESULT   {info['Status']}, severity {info.get('Severity', 'not set yet')}\n")

    groups = defaultdict(list)
    for indicator in report["Indicators"]:
        groups[indicator["IndicatorType"]].append(describe(indicator["IndicatorType"], indicator["IndicatorDetail"]))
    for kind, heading in HEADINGS.items():
        if groups[kind]:
            print(heading)
            for line in groups[kind]:
                print(f"    - {line}")

    if not report["Indicators"]:
        print("No indicators found. That is not proof of safety: check the window and how old the graph is.")
        return

    print("\nWHAT TO DO NEXT")
    if info.get("EntityType") == "IAM_ROLE":
        print("    1. Contain: IAM > Roles > Revoke active sessions (blocks credentials issued before now).")
    else:
        print("    1. Contain: deactivate the user's access keys and disable console sign-in.")
    print("    2. Isolate the source workload with a no-traffic security group. Do not terminate it: keep the evidence.")
    print("    3. Prove impact: use CloudTrail S3 data events to see which objects were read, if you log them.")
    print("    4. Fix the cause, then set the Security Hub findings to RESOLVED.")


if __name__ == "__main__":
    main()
