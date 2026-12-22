#!/usr/bin/env python3
"""who_did_it.py: turn raw CloudTrail JSON into "who did what, when, from where" + risk flags.

Reads any of:
  - `aws cloudtrail lookup-events` output        {"Events": [{"CloudTrailEvent": "<json>"}, ...]}
  - a CloudTrail log file from S3 (.json or .json.gz) {"Records": [...]}
  - a plain JSON list of events

Usage:
  python3 who_did_it.py sample-cloudtrail-records.json
  python3 who_did_it.py events.json --risky-only
  aws cloudtrail lookup-events --max-results 50 > events.json && python3 who_did_it.py events.json
"""
import argparse
import gzip
import json
import sys

TRAIL_TAMPERING = {"StopLogging", "DeleteTrail", "UpdateTrail", "PutEventSelectors",
                   "StopConfigurationRecorder", "DeleteConfigurationRecorder", "DeleteDeliveryChannel"}
SENSITIVE = {"PutBucketPolicy", "DeletePublicAccessBlock", "PutBucketPublicAccessBlock", "DeleteBucket",
             "CreateAccessKey", "CreateUser", "AttachUserPolicy", "PutUserPolicy", "DeleteDBInstance",
             "ScheduleKeyDeletion", "DisableKey", "ModifyDBInstance"}
OPEN_WORLD = {"0.0.0.0/0", "::/0"}


def load(path):
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rt") as fh:
        data = json.load(fh)
    if isinstance(data, dict) and "Records" in data:
        return data["Records"]
    if isinstance(data, dict) and "Events" in data:
        return [json.loads(e["CloudTrailEvent"]) for e in data["Events"]]
    if isinstance(data, list):
        return data
    sys.exit("Unknown format: expected Records, Events or a list")


def who(ev):
    ui = ev.get("userIdentity", {})
    kind = ui.get("type", "?")
    if kind == "Root":
        return "ROOT"
    if kind == "AssumedRole":
        role = ui.get("sessionContext", {}).get("sessionIssuer", {}).get("userName", "?")
        session = ui.get("arn", "").rsplit("/", 1)[-1]
        return f"role/{role} ({session})"
    if kind == "IAMUser":
        return f"user/{ui.get('userName', '?')}"
    if kind == "AWSService":
        return ui.get("invokedBy", "aws-service")
    return ui.get("arn", kind)


def open_cidrs(ev):
    """CIDRs opened by AuthorizeSecurityGroupIngress (both request shapes CloudTrail uses)."""
    rp = ev.get("requestParameters") or {}
    found = []
    if rp.get("cidrIp"):
        found.append(rp["cidrIp"])
    for perm in (rp.get("ipPermissions") or {}).get("items", []):
        port = f"{perm.get('fromPort', '*')}"
        for r in (perm.get("ipRanges") or {}).get("items", []):
            found.append(f"{r.get('cidrIp')}:{port}")
        for r in (perm.get("ipv6Ranges") or {}).get("items", []):
            found.append(f"{r.get('cidrIpv6')}:{port}")
    return found


def risk(ev):
    name, err = ev.get("eventName", ""), ev.get("errorCode")
    ui = ev.get("userIdentity", {})
    if name in TRAIL_TAMPERING:
        return "CRITICAL", "audit tampering" + (" (blocked)" if err else "")
    if ui.get("type") == "Root" and ev.get("eventType") != "AwsServiceEvent":
        return "HIGH", "root user used"
    if name == "ConsoleLogin":
        mfa = (ev.get("additionalEventData") or {}).get("MFAUsed")
        result = (ev.get("responseElements") or {}).get("ConsoleLogin")
        if result == "Failure":
            return "MEDIUM", "failed console login"
        if mfa != "Yes" and ui.get("type") == "IAMUser":
            return "HIGH", "console login without MFA"
    if name == "AuthorizeSecurityGroupIngress":
        wide = [c for c in open_cidrs(ev) if c.split(":")[0] in OPEN_WORLD]
        if wide:
            return "HIGH", "opened to the internet: " + ", ".join(wide)
    if err and ("AccessDenied" in err or "Unauthorized" in err):
        return "MEDIUM", f"denied ({err})"
    if name in SENSITIVE:
        return "MEDIUM", "sensitive change"
    return "", ""


def resource_hint(ev):
    rp = ev.get("requestParameters") or {}
    for key in ("groupId", "bucketName", "name", "instanceId", "keyId", "userName", "target", "secretId"):
        if key in rp:
            return f"{key}={rp[key]}"
    items = (rp.get("instancesSet") or {}).get("items") or []
    if items:
        return "instanceId=" + items[0].get("instanceId", "?")
    return ""


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("file")
    ap.add_argument("--risky-only", action="store_true", help="only show events with a risk flag")
    args = ap.parse_args()

    events = sorted(load(args.file), key=lambda e: e.get("eventTime", ""))
    shown = 0
    for ev in events:
        level, why = risk(ev)
        if args.risky_only and not level:
            continue
        shown += 1
        src = ev.get("eventSource", "").replace(".amazonaws.com", "")
        print(f"{ev.get('eventTime', '?')}  {level or 'info':<8} {who(ev)}")
        print(f"    did   {src}:{ev.get('eventName')} {resource_hint(ev)}  in {ev.get('awsRegion')}")
        print(f"    from  {ev.get('sourceIPAddress')}  via {str(ev.get('userAgent', ''))[:60]}")
        if ev.get("errorCode"):
            print(f"    result {ev['errorCode']}: {str(ev.get('errorMessage', ''))[:90]}")
        if why:
            print(f"    ⚠️  {why}")
    flagged = sum(1 for e in events if risk(e)[0])
    print(f"\n{len(events)} events read, {shown} shown, {flagged} flagged.")


if __name__ == "__main__":
    main()
