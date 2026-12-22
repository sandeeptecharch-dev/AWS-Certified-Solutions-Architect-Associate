#!/usr/bin/env python3
"""Find holes in the edge: distributions without WAF, and load balancers attackers can reach directly.

  python3 edge_audit.py --sample sample-edge.json      # offline
  python3 edge_audit.py --region ap-south-1            # live, read-only (pip install boto3)

Live mode needs: cloudfront:ListDistributions, elasticloadbalancing:Describe*, ec2:DescribeSecurityGroups,
wafv2:GetWebACLForResource. It changes nothing and costs nothing.
"""
import argparse
import json


def check_distribution(dist):
    if not dist.get("web_acl"):
        yield "HIGH", "no web ACL on this distribution", "associate a CLOUDFRONT-scope web ACL (us-east-1)"


def check_alb(alb):
    if alb["scheme"] != "internet-facing":
        return
    open_to_world = any(c in ("0.0.0.0/0", "::/0") for c in alb["allowed_sources"])
    if open_to_world and not alb["header_lock"]:
        if alb["web_acl"]:
            yield "MEDIUM", "reachable without CloudFront, only its own web ACL protects it", \
                "restrict the SG to the CloudFront prefix list and check a secret header (or use VPC origins)"
        else:
            yield "HIGH", "open to the internet with no web ACL: attackers can skip CloudFront", \
                "use VPC origins, or lock the SG + header; add a web ACL if it must stay public"
    elif open_to_world:
        yield "LOW", "header lock works, but packets still reach the ALB", \
            "restrict the SG to the CloudFront prefix list too"
    elif not alb["header_lock"] and any(s.startswith("pl-") for s in alb["allowed_sources"]):
        yield "LOW", "SG allows only the CloudFront prefix list, but ANY CloudFront customer can use that prefix list", \
            "also check a secret header, or use VPC origins"


def audit(data):
    rows = []
    for dist in data["distributions"]:
        rows += [("CloudFront", dist["name"], *finding) for finding in check_distribution(dist)]
    for alb in data["load_balancers"]:
        rows += [("ALB", alb["name"], *finding) for finding in check_alb(alb)]
    order = {"HIGH": 0, "MEDIUM": 1, "LOW": 2}
    for kind, name, level, problem, fix in sorted(rows, key=lambda r: order[r[2]]):
        print(f"{level:<7}{kind:<11}{name}\n       problem: {problem}\n       fix:     {fix}")
    total = len(data["distributions"]) + len(data["load_balancers"])
    print(f"\nChecked {total} resources, {len(rows)} findings, {sum(r[2] == 'HIGH' for r in rows)} HIGH")


def read_live(region):
    import boto3
    elb, ec2 = boto3.client("elbv2", region_name=region), boto3.client("ec2", region_name=region)
    waf, cloudfront = boto3.client("wafv2", region_name=region), boto3.client("cloudfront")
    data = {"distributions": [], "load_balancers": []}
    for page in cloudfront.get_paginator("list_distributions").paginate():
        for dist in page["DistributionList"].get("Items", []):
            names = dist["Aliases"].get("Items") or [dist["DomainName"]]
            data["distributions"].append({"name": names[0], "web_acl": dist.get("WebACLId", "")})
    for page in elb.get_paginator("describe_load_balancers").paginate():
        for lb in page["LoadBalancers"]:
            if lb["Type"] != "application":
                continue
            sources = []
            if lb.get("SecurityGroups"):
                for group in ec2.describe_security_groups(GroupIds=lb["SecurityGroups"])["SecurityGroups"]:
                    for rule in group["IpPermissions"]:
                        sources += [r["CidrIp"] for r in rule.get("IpRanges", [])]
                        sources += [r["CidrIpv6"] for r in rule.get("Ipv6Ranges", [])]
                        sources += [r["PrefixListId"] for r in rule.get("PrefixListIds", [])]
            acl = waf.get_web_acl_for_resource(ResourceArn=lb["LoadBalancerArn"]).get("WebACL", {})
            data["load_balancers"].append({
                "name": lb["LoadBalancerName"], "scheme": lb["Scheme"], "web_acl": acl.get("Name", ""),
                "allowed_sources": sources, "header_lock": has_header_lock(elb, lb["LoadBalancerArn"])})
    return data


def has_header_lock(elb, lb_arn):
    """True if every listener that serves traffic refuses requests by default and has a header rule."""
    serving = 0
    for listener in elb.describe_listeners(LoadBalancerArn=lb_arn)["Listeners"]:
        rules = elb.describe_rules(ListenerArn=listener["ListenerArn"])["Rules"]
        default = next(r for r in rules if r["IsDefault"])["Actions"][-1]
        if default["Type"] == "redirect":             # HTTP -> HTTPS redirect serves nothing
            continue
        serving += 1
        refuses = default["Type"] == "fixed-response" and default["FixedResponseConfig"]["StatusCode"].startswith("4")
        others = [r for r in rules if not r["IsDefault"]]
        if not refuses or not all(any(c["Field"] == "http-header" for c in r["Conditions"]) for r in others):
            return False
    return serving > 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--sample", help="JSON file with distributions and load_balancers")
    source.add_argument("--region", help="audit your account in this Region")
    args = parser.parse_args()
    if args.sample:
        with open(args.sample, encoding="utf-8") as handle:
            audit(json.load(handle))
    else:
        audit(read_live(args.region))
