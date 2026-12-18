#!/usr/bin/env python3
"""Explain VPC Flow Log records in plain English (lesson 2.7.3). FREE: works offline on a text file.

Understands the default format (14 fields) and the ShopFast custom format (24 fields, see
enable-flow-logs.sh). Pass --format "<field names>" for any other custom format.

For every record it prints: verdict, direction, who -> whom, service name, size, TCP flags, path.
Then a summary with hints, including the classic NACL symptom:
    ingress ACCEPT + egress REJECT of the reply  ->  a NACL is dropping return traffic.

Usage:
  python3 flow_log_explain.py sample-flow-records.txt
  aws logs filter-log-events --log-group-name /shopfast/lab27/vpc-flow --query 'events[].message' \
      --output text | tr '\t' '\n' | python3 flow_log_explain.py -
"""
import argparse
import collections
import sys

DEFAULT_FIELDS = ("version account-id interface-id srcaddr dstaddr srcport dstport protocol packets bytes "
                  "start end action log-status").split()
SHOPFAST_FIELDS = DEFAULT_FIELDS + ("vpc-id subnet-id instance-id tcp-flags pkt-srcaddr pkt-dstaddr az-id "
                                    "flow-direction traffic-path pkt-dst-aws-service").split()
PROTO = {"6": "TCP", "17": "UDP", "1": "ICMP", "58": "ICMPv6"}
PORTS = {22: "SSH", 80: "HTTP", 443: "HTTPS", 3389: "RDP", 5432: "PostgreSQL", 3306: "MySQL",
         6379: "Redis", 8080: "app", 53: "DNS", 4444: "⚠️ suspicious (common malware/C2 port)"}
PATH = {"1": "same VPC (e.g. via NAT gateway or ENI)", "2": "IGW or gateway endpoint", "3": "virtual private gateway",
        "4": "intra-Region peering", "5": "inter-Region peering", "6": "Local/Wavelength Zone",
        "7": "gateway VPC endpoint", "8": "internet gateway", "9": "automated internet firewall"}
FLAGS = {1: "FIN", 2: "SYN", 4: "RST", 18: "SYN-ACK"}


def human(n):
    n = float(n)
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024:
            return f"{n:.1f} {unit}" if unit != "B" else f"{int(n)} B"
        n /= 1024
    return f"{n:.1f} PB"


def flags_text(v):
    if v in ("-", "", None):
        return ""
    v = int(v)
    if v in FLAGS:
        return FLAGS[v]
    return "+".join(name for bit, name in ((2, "SYN"), (1, "FIN"), (4, "RST")) if v & bit) or "ACK/PSH only"


def service(port):
    try:
        return PORTS.get(int(port), "")
    except ValueError:
        return ""


def parse(lines, fields=None):
    for line in lines:
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        names = fields or (SHOPFAST_FIELDS if len(parts) == len(SHOPFAST_FIELDS) else DEFAULT_FIELDS)
        if len(parts) != len(names):
            print(f"  ? skipped (expected {len(names)} fields, got {len(parts)}): {line[:60]}", file=sys.stderr)
            continue
        yield dict(zip(names, parts))


def explain(r):
    if r.get("log-status") in ("NODATA", "SKIPDATA"):
        why = "no traffic in this window" if r["log-status"] == "NODATA" else "records SKIPPED (capacity/internal error)"
        return f"  ·  {r['log-status']:<8} {r['interface-id']}: {why}"
    d = r.get("flow-direction", "-")
    proto = PROTO.get(r["protocol"], r["protocol"])
    svc = service(r["dstport"]) or service(r["srcport"])
    real_src, real_dst = r.get("pkt-srcaddr", "-"), r.get("pkt-dstaddr", "-")
    via = f"  [real {real_src} -> {real_dst}]" if real_src not in ("-", r["srcaddr"]) or real_dst not in ("-", r["dstaddr"]) else ""
    extra = []
    if flags_text(r.get("tcp-flags")):
        extra.append(flags_text(r.get("tcp-flags")))
    if r.get("traffic-path", "-") != "-":
        extra.append("path: " + PATH.get(r["traffic-path"], r["traffic-path"]))
    if r.get("pkt-dst-aws-service", "-") != "-":
        extra.append("AWS service: " + r["pkt-dst-aws-service"])
    icon = "✅" if r["action"] == "ACCEPT" else "❌"
    return (f"  {icon} {r['action']:<6} {d:<7} {r['srcaddr']}:{r['srcport']} -> {r['dstaddr']}:{r['dstport']} {proto}"
            f"{' (' + svc + ')' if svc else ''}  {r['packets']} pkts {human(r['bytes'])}{via}"
            f"{'  · ' + ', '.join(extra) if extra else ''}  on {r['interface-id']}")


def summarize(records):
    hints = []
    acc = sum(r.get("action") == "ACCEPT" for r in records)
    rej = sum(r.get("action") == "REJECT" for r in records)
    hints.append(f"{len(records)} records: {acc} ACCEPT, {rej} REJECT")
    ingress_ok = {(r["interface-id"], r["srcaddr"], r["srcport"], r["dstaddr"], r["dstport"])
                  for r in records if r.get("action") == "ACCEPT" and r.get("flow-direction") == "ingress"}
    for r in records:
        if r.get("action") == "REJECT" and r.get("flow-direction") == "egress":
            req = (r["interface-id"], r["dstaddr"], r["dstport"], r["srcaddr"], r["srcport"])
            if req in ingress_ok:
                hints.append(f"🔎 NACL suspect on {r['interface-id']}: request {r['dstaddr']} -> {r['srcaddr']}:{r['srcport']} "
                             f"was ACCEPTed, but the reply to port {r['dstport']} was REJECTed. SGs never block replies: "
                             f"open outbound 1024-65535 on the subnet's NACL.")
    scans = collections.Counter(r["srcaddr"] for r in records
                                if r.get("action") == "REJECT" and r.get("flow-direction", "ingress") == "ingress")
    for src, n in scans.items():
        ports = sorted({r["dstport"] for r in records if r["srcaddr"] == src and r.get("action") == "REJECT"}, key=int)
        if len(ports) >= 2:
            hints.append(f"🛡️ {src} was rejected on {len(ports)} ports ({', '.join(ports)}): looks like a port scan. "
                         f"SGs did their job; consider a NACL deny or WAF IP set if it continues.")
        elif n:
            hints.append(f"🔒 {src} rejected on port {ports[0]} ({service(ports[0]) or 'tcp'}): check the destination SG "
                         f"(is {src}'s SG allowed?) and the subnet NACL.")
    big = [r for r in records if r.get("bytes", "-").isdigit() and int(r["bytes"]) > 1024 ** 3]
    for r in big:
        hints.append(f"🚨 {human(r['bytes'])} in one window from {r.get('pkt-srcaddr', r['srcaddr'])} to "
                     f"{r['dstaddr']}:{r['dstport']} {service(r['dstport'])}: investigate (exfiltration / crypto-mining?).")
    return hints


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("file", help="text file with one record per line, or - for stdin")
    ap.add_argument("--format", help='custom field list, e.g. "version interface-id srcaddr ..."')
    a = ap.parse_args()
    src = sys.stdin if a.file == "-" else open(a.file)
    fields = a.format.replace("${", "").replace("}", "").split() if a.format else None
    records = list(parse(src, fields))
    for r in records:
        print(explain(r))
    print("\nSummary")
    for h in summarize([r for r in records if r.get("log-status") == "OK"]):
        print("  " + h)


if __name__ == "__main__":
    main()
