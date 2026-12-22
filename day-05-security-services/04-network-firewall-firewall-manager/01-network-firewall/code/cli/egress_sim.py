#!/usr/bin/env python3
"""Simulate ShopFast's strict-order egress policy on sample connections. No AWS account needed.

  python3 egress_sim.py                              # use the two sample files
  python3 egress_sim.py --domains my-domains.txt     # try your own allow list

It is a teaching model, not Suricata: it checks who starts the connection, the protocol,
the port and the domain name, in the same order as the lesson's rule groups.
"""
import argparse
import ipaddress
import json
import pathlib

HERE = pathlib.Path(__file__).resolve().parent
HOME = [ipaddress.ip_network(c) for c in ("10.0.0.0/16", "10.1.0.0/16", "10.2.0.0/16", "10.3.0.0/16")]
NONPROD = HOME[1:3]
PROTECTED = [HOME[0], HOME[3]]
PAYMENTS = [HOME[3]]
PAYMENTS_CLIENTS = [ipaddress.ip_network(c) for c in ("10.0.16.0/20", "10.0.32.0/20", "10.0.48.0/20")]


def inside(ip, nets):
    return any(ipaddress.ip_address(ip) in n for n in nets)


def domain_match(name, patterns):
    """'.github.com' matches github.com and every subdomain; 'pypi.org' matches only itself."""
    name = (name or "").lower().rstrip(".")
    for p in patterns:
        p = p.lower()
        if name == p.lstrip(".") or (p.startswith(".") and name.endswith(p)):
            return p
    return None


def decide(c, allowed):
    """Return (verdict, reason). First match wins: that is what strict order means."""
    src, dst, proto, port, sni = c["src"], c["dst"], c["proto"], c["port"], c.get("sni")
    outbound = inside(src, HOME) and not inside(dst, HOME)
    # Priority 100: baseline deny
    if inside(src, NONPROD) and inside(dst, PROTECTED):
        return "DROP", "100 baseline-deny: nonprod to prod or payments"
    if outbound and proto == "udp":
        return "DROP", "100 baseline-deny: outbound UDP"
    if outbound and port != 443:
        return "DROP", f"100 baseline-deny: outbound port {port} is not 443"
    # Priority 200: east-west allow
    if inside(src, PAYMENTS_CLIENTS) and inside(dst, PAYMENTS) and proto == "tcp" and port == 443:
        return "PASS", "200 east-west: prod app to payments API"
    # Priority 300: egress domain allow list
    if outbound:
        hit = domain_match(sni, allowed)
        if hit:
            return "PASS", f"300 egress-domains: {hit}"
    return "DROP", "default action: no rule matched"


def read_domains(path):
    lines = (x.strip() for x in pathlib.Path(path).read_text().splitlines())
    return [x for x in lines if x and not x.startswith("#")]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--connections", default=HERE / "sample-connections.json")
    ap.add_argument("--domains", default=HERE / "sample-domains.txt")
    a = ap.parse_args()
    allowed = read_domains(a.domains)
    dropped = 0
    for c in json.loads(pathlib.Path(a.connections).read_text()):
        verdict, why = decide(c, allowed)
        dropped += verdict == "DROP"
        target = c.get("sni") or c["dst"]
        print(f"{'✅' if verdict == 'PASS' else '⛔'} {verdict}  {c['who']:<18} → {target}:{c['port']}/{c['proto']}\n"
              f"          {why}")
        if verdict == "PASS" and c.get("real_owner"):
            print(f"          ⚠️  but {c['dst']} really belongs to {c['real_owner']}: the SNI is a lie")
    print(f"\n{dropped} dropped. An empty 'default action' list means your allow list is complete.")


if __name__ == "__main__":
    main()
