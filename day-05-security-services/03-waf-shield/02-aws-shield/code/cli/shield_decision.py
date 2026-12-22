#!/usr/bin/env python3
"""What would Shield Advanced really add to the monthly bill? No AWS call.

  python3 shield_decision.py --cloudfront-tb 60 --alb-tb 4 --waf-bill 634 --attack-cost 9000

--waf-bill     your monthly AWS WAF bill on protected resources that Shield Advanced would cover
               (web ACLs, rules, basic requests, Anti-DDoS group; NOT Bot Control or Fraud Control)
--attack-cost  what one big attack costs you in extra AWS usage (scaling, data transfer), in USD
Prices checked December 2026: $3,000/month per organization, 1-YEAR commitment, plus data transfer out fees.
"""
import argparse

GB_PER_TB = 1024
CLOUDFRONT = [(100, 0.025), (400, 0.020), (500, 0.015), (float("inf"), 0.010)]   # (TB in tier, $/GB)
ALB_OR_EC2 = [(100, 0.05), (400, 0.04), (float("inf"), 0.03)]


def tiered(terabytes, tiers):
    cost = 0.0
    for size, price in tiers:
        used = min(terabytes, size)
        cost += used * GB_PER_TB * price
        terabytes -= used
        if terabytes <= 0:
            break
    return cost


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--cloudfront-tb", type=float, default=0)
    p.add_argument("--alb-tb", type=float, default=0, help="data out of protected ALBs and Elastic IPs to the internet")
    p.add_argument("--waf-bill", type=float, default=0)
    p.add_argument("--attack-cost", type=float, default=0)
    a = p.parse_args()
    lines = [("Subscription", 3000.0),
             ("Data transfer fee, CloudFront", tiered(a.cloudfront_tb, CLOUDFRONT)),
             ("Data transfer fee, ALB / Elastic IP", tiered(a.alb_tb, ALB_OR_EC2)),
             ("WAF charges now included", -a.waf_bill)]
    for name, cost in lines:
        print(f"{name:<38} ${cost:>11,.2f}")
    net = sum(cost for _, cost in lines)
    print(f"{'NET EXTRA per month':<38} ${net:>11,.2f}")
    print(f"{'NET EXTRA for the 1-year commitment':<38} ${net * 12:>11,.2f}")
    if a.attack_cost > 0 and net > 0:
        print(f"\nOn cost protection alone it pays back only after {net * 12 / a.attack_cost:.1f} such attacks a year.")
    print("\nMoney is only half of it. Ask also: what does one hour of downtime cost us, do we need the Shield\n"
          "Response Team at 3 AM, and do we have Business or Enterprise Support (required to use that team)?")
