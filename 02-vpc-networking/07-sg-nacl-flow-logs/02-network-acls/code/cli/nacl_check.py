#!/usr/bin/env python3
"""Offline NACL simulator (lesson 2.7.2). FREE: no AWS calls.

Given a NACL (JSON) and one TCP connection, it shows which rule matches
  1. the REQUEST packet, and
  2. the REPLY packet (source/destination swapped: this is where stateless NACLs bite).

--side dst (default): the NACL sits on the DESTINATION's subnet  -> request = inbound,  reply = outbound
--side src          : the NACL sits on the SOURCE's subnet       -> request = outbound, reply = inbound

JSON format (rule "*" = the final deny is added automatically):
  {"name": "data-nacl",
   "inbound":  [{"rule": 100, "protocol": "tcp", "from": 5432, "to": 5432, "cidr": "10.0.16.0/20", "action": "allow"}],
   "outbound": [{"rule": 100, "protocol": "all", "cidr": "0.0.0.0/0", "action": "allow"}]}

Usage:
  python3 nacl_check.py --rules sample-data-nacl.json --src 10.0.16.25 --sport 49152 --dst 10.0.64.10 --dport 5432
"""
import argparse
import ipaddress
import json
import sys


def match(rules, ip, port):
    """Return the first rule (lowest number) that matches a TCP packet to/from ip on port."""
    for r in sorted(rules, key=lambda r: r["rule"]):
        if ipaddress.ip_address(ip) not in ipaddress.ip_network(r["cidr"], strict=False):
            continue
        proto = r.get("protocol", "tcp").lower()
        if proto in ("all", "-1") or (proto in ("tcp", "6") and r["from"] <= port <= r["to"]):
            return r
    return {"rule": "*", "action": "deny"}


def check(nacl, src, sport, dst, dport, side="dst"):
    """Return [(label, direction, text, rule, action)] for request and reply."""
    if side == "dst":
        # Inbound rules look at the SOURCE address; outbound rules at the DESTINATION address.
        req = ("REQUEST", "inbound", match(nacl["inbound"], src, dport))
        rep = ("REPLY", "outbound", match(nacl["outbound"], src, sport))
    else:
        req = ("REQUEST", "outbound", match(nacl["outbound"], dst, dport))
        rep = ("REPLY", "inbound", match(nacl["inbound"], dst, sport))
    flows = {"REQUEST": f"{src}:{sport} -> {dst}:{dport}", "REPLY": f"{dst}:{dport} -> {src}:{sport}"}
    return [(label, direction, flows[label], r["rule"], r["action"].upper()) for label, direction, r in (req, rep)]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rules", required=True, help="NACL JSON file")
    ap.add_argument("--src", required=True)
    ap.add_argument("--sport", type=int, default=49152, help="client's ephemeral port (default 49152)")
    ap.add_argument("--dst", required=True)
    ap.add_argument("--dport", type=int, required=True)
    ap.add_argument("--side", choices=["dst", "src"], default="dst")
    a = ap.parse_args()
    nacl = json.load(open(a.rules))
    print(f"NACL {nacl.get('name', a.rules)} on the {'destination' if a.side == 'dst' else 'source'} subnet")
    ok = True
    for label, direction, text, rule, action in check(nacl, a.src, a.sport, a.dst, a.dport, a.side):
        note = "   <- stateless trap: the reply needs its own rule" if label == "REPLY" and action == "DENY" else ""
        print(f"  {label:<8} {direction:<8} {text:<40} matched rule {str(rule):<4} {action}{note}")
        ok = ok and action == "ALLOW"
    print("  ✅ connection works" if ok else "  ❌ connection times out")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
