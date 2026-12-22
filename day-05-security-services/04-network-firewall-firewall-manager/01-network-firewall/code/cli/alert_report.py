#!/usr/bin/env python3
"""Summarise Network Firewall ALERT logs: who was blocked, going where, and by which rule.

  python3 alert_report.py sample-alerts.json     # practice data
  python3 alert_report.py alerts.json            # written by ./nfw-lab.sh logs

Input: a JSON list of log events (objects, or JSON strings as CloudWatch Logs returns them).
"""
import collections
import json
import pathlib
import sys


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    rows = json.loads(pathlib.Path(sys.argv[1]).read_text()) or []
    blocked, allowed = collections.Counter(), 0
    for row in rows:
        event = (json.loads(row) if isinstance(row, str) else row).get("event", {})
        alert = event.get("alert")
        if not alert:
            continue
        if alert.get("action") != "blocked":
            allowed += 1
            continue
        name = event.get("tls", {}).get("sni") or event.get("http", {}).get("hostname") or "(no name)"
        blocked[(event.get("src_ip", "?"), name, f"{event.get('dest_ip', '?')}:{event.get('dest_port', '?')}",
                 alert.get("signature", "?"))] += 1

    if not blocked:
        print(f"No blocked connections ({allowed} allowed alerts). Logs can take a few minutes to arrive.")
        return
    print(f"{'COUNT':>5}  {'SOURCE':<13} {'NAME':<28} {'DESTINATION':<20} RULE")
    for (src, name, dst, rule), n in blocked.most_common():
        print(f"{n:>5}  {src:<13} {name:<28} {dst:<20} {rule}")

    per_source = collections.defaultdict(set)
    for (src, name, dst, _), _n in blocked.items():
        per_source[src].add((name, dst))
    print()
    for src, targets in sorted(per_source.items(), key=lambda kv: -len(kv[1])):
        if len(targets) >= 3:
            print(f"🚨 {src} was blocked on {len(targets)} different targets: investigate this workload first.")
        else:
            print(f"🔎 {src}: probably a dependency missing from the allow list. Ask the owner.")


if __name__ == "__main__":
    main()
