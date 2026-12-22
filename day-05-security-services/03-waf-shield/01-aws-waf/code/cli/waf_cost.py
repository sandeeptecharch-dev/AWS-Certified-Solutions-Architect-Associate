#!/usr/bin/env python3
"""Estimate the monthly AWS WAF bill: today's price list and the one that starts on 1 February 2027.

  python3 waf_cost.py --acls 2 --rules 16 --resources 2 --requests 800 --antiddos-acls 1
  python3 waf_cost.py --acls 1 --rules 10 --resources 30 --requests 3

Prices checked December 2026 (USD). Requests are in MILLIONS per month, summed over all web ACLs:
a request that passes CloudFront AND an ALB web ACL counts twice. Not included: Fraud Control, CAPTCHA,
Marketplace rules, bodies over the default size, CloudWatch Logs, Shield Advanced discounts. No AWS call.
"""
import argparse
import math


def today(a):
    lines = {"Web ACLs ($5 each)": 5 * a.acls, "Rules and rule groups ($1 each)": 1 * a.rules}
    # Above 1,500 WCU: +$0.20 per million for each extra 500 WCU
    steps = max(0, math.ceil((a.wcu - 1500) / 500))
    lines[f"Requests (${0.60 + 0.20 * steps:.2f}/M at {a.wcu} WCU)"] = a.requests * (0.60 + 0.20 * steps)
    if a.antiddos_acls:
        share = a.requests * a.antiddos_acls / a.acls
        lines["Anti-DDoS group ($20 + $0.15/M)"] = 20 * a.antiddos_acls + 0.15 * share
    if a.bot_targeted:
        lines["Bot Control targeted ($10 + $10/M after 1M free)"] = 10 + 10 * max(0, a.bot_targeted - 1)
    return lines


def feb_2027(a):
    lines = {
        "Protected resources ($0.01/h = $7.30)": 7.30 * a.resources,
        "Requests ($0.60/M)": 0.60 * a.requests,
        "Web ACLs, rules, Anti-DDoS group, WCU to 2,500": 0.0,
    }
    if a.bot_targeted:
        lines["Premium requests: Bot Control targeted ($5/M)"] = 5 * a.bot_targeted
    return lines


def show(title, lines):
    print(title)
    for name, cost in lines.items():
        print(f"  {name:<52} ${cost:>10,.2f}")
    print(f"  {'TOTAL per month':<52} ${sum(lines.values()):>10,.2f}\n")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--acls", type=int, default=1)
    p.add_argument("--rules", type=int, default=6, help="your rules + managed rule groups, over all web ACLs")
    p.add_argument("--resources", type=int, default=1, help="associated CloudFront distributions, ALBs, APIs")
    p.add_argument("--requests", type=float, default=10, help="million requests per month")
    p.add_argument("--wcu", type=int, default=1500, help="WCU per web ACL")
    p.add_argument("--antiddos-acls", type=int, default=0, help="web ACLs with the Anti-DDoS rule group")
    p.add_argument("--bot-targeted", type=float, default=0, help="million requests seen by Bot Control targeted")
    args = p.parse_args()
    if args.acls < 1 or args.antiddos_acls > args.acls:
        p.error("--acls must be at least 1 and not smaller than --antiddos-acls")
    show("Until 31 January 2027", today(args))
    show("From 1 February 2027", feb_2027(args))
