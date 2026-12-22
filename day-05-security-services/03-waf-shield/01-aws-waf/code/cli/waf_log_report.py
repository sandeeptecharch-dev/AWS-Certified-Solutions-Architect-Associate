#!/usr/bin/env python3
"""Explain AWS WAF logs: what was blocked, by which rule, and what may be a FALSE POSITIVE.

  python3 waf_log_report.py sample-waf-logs.jsonl
  python3 waf_log_report.py waf-logs.json         # output of: aws logs filter-log-events ... > waf-logs.json

Reads one JSON record per line, or the JSON output of `aws logs filter-log-events`. No AWS call.
"""
import argparse
import json
from collections import Counter, defaultdict

# If at least this many different clients trip one rule on one path, real users are probably being hurt.
FALSE_POSITIVE_CLIENTS = 4


def load(path):
    with open(path, encoding="utf-8") as handle:
        text = handle.read().strip()
    if not text:
        return []
    try:
        data = json.loads(text)
    except json.JSONDecodeError:                      # one record per line
        return [json.loads(line) for line in text.splitlines() if line.strip()]
    if "events" in data:                              # filter-log-events output
        return [json.loads(event["message"]) for event in data["events"]]
    return [data]


def matches(record):
    """Yield (rule, effect) for every rule that matched. effect = the action, or 'WOULD BLOCK' for Count."""
    inner = {}
    counted = []
    for group in record.get("ruleGroupList") or []:
        short = group["ruleGroupId"].split("#")[-1] if "#" in group["ruleGroupId"] else group["ruleGroupId"]
        if group.get("terminatingRule"):
            inner[group["ruleGroupId"]] = f"{short}/{group['terminatingRule']['ruleId']}"
        for rule in (group.get("excludedRules") or []) + (group.get("nonTerminatingMatchingRules") or []):
            counted.append(f"{short}/{rule['ruleId']}")
    if record["action"] != "ALLOW":
        name = next(iter(inner.values()), record["terminatingRuleId"])
        yield name, record["action"]
        for rule in counted:
            yield rule, "COUNT"
        return
    for name in list(inner.values()) + counted:
        yield name, "WOULD BLOCK"
    for rule in record.get("nonTerminatingMatchingRules") or []:
        if not inner:                                 # custom rule in Count mode
            yield rule["ruleId"], "WOULD BLOCK"


def report(records):
    if not records:
        print("No records. Logs arrive a few minutes after the requests.")
        return
    actions = Counter(r["action"] for r in records)
    print(f"{len(records)} requests: " + ", ".join(f"{k} {v}" for k, v in actions.most_common()))

    rules, clients = Counter(), defaultdict(set)
    for record in records:
        request = record["httpRequest"]
        for rule, effect in matches(record):
            key = (rule, effect, request["uri"])
            rules[key] += 1
            clients[key].add(request["clientIp"])

    print(f"\n{'RULE':<58} {'EFFECT':<12} {'PATH':<24} {'REQ':>4} {'IPs':>4}  HINT")
    for (rule, effect, uri), count in rules.most_common():
        ips = len(clients[(rule, effect, uri)])
        hint = ""
        if ips >= FALSE_POSITIVE_CLIENTS:
            hint = "many clients: check for a FALSE POSITIVE"
        elif count >= 5:
            hint = "few clients, many requests: looks like an attack"
        print(f"{rule:<58} {effect:<12} {uri:<24} {count:>4} {ips:>4}  {hint}")

    print("\nTop clients with a match")
    top = Counter(r["httpRequest"]["clientIp"] for r in records if any(True for _ in matches(r)))
    country = {r["httpRequest"]["clientIp"]: r["httpRequest"].get("country", "-") for r in records}
    for ip, count in top.most_common(5):
        print(f"  {ip:<16} {country[ip]:<3} {count}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("file")
    report(load(parser.parse_args().file))
