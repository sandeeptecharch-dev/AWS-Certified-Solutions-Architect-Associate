#!/usr/bin/env python3
"""Print the lab web ACL rules as JSON (AWS WAFv2 format). No AWS call, no cost.

  python3 rules.py --mode count
  python3 rules.py --mode block --fix-uploads
"""
import argparse
import json

UPLOAD_PATH = "/api/reviews/photos"
BIG_BODY_LABEL = "awswaf:managed:aws:core-rule-set:SizeRestrictions_Body"


def visibility(name):
    return {"SampledRequestsEnabled": True, "CloudWatchMetricsEnabled": True, "MetricName": name}


def managed(name, priority, group, mode, count_rules=()):
    """An AWS managed rule group. OverrideAction Count = the whole group only watches."""
    statement = {"VendorName": "AWS", "Name": group}
    if count_rules:
        statement["RuleActionOverrides"] = [{"Name": r, "ActionToUse": {"Count": {}}} for r in count_rules]
    return {
        "Name": name, "Priority": priority,
        "Statement": {"ManagedRuleGroupStatement": statement},
        "OverrideAction": {"Count": {}} if mode == "count" else {"None": {}},
        "VisibilityConfig": visibility(name),
    }


def path_starts_with(prefix):
    return {"ByteMatchStatement": {
        "SearchString": prefix, "FieldToMatch": {"UriPath": {}}, "PositionalConstraint": "STARTS_WITH",
        "TextTransformations": [{"Priority": 0, "Type": "NONE"}]}}


def rate_limit_login(mode):
    """More than 50 requests to /login from one IP in 60 seconds. Production uses 5 minutes and a higher limit."""
    return {
        "Name": "rate-limit-login", "Priority": 20,
        "Statement": {"RateBasedStatement": {
            "Limit": 50, "EvaluationWindowSec": 60, "AggregateKeyType": "IP",
            "ScopeDownStatement": path_starts_with("/login")}},
        "Action": {"Count": {}} if mode == "count" else {
            "Block": {"CustomResponse": {"ResponseCode": 429}}},
        "VisibilityConfig": visibility("rate-limit-login"),
    }


def block_big_bodies_except_uploads(mode):
    """Runs AFTER the core rule set: the label says 'body too big', we decide where that is OK."""
    return {
        "Name": "big-body-outside-uploads", "Priority": 50,
        "Statement": {"AndStatement": {"Statements": [
            {"LabelMatchStatement": {"Scope": "LABEL", "Key": BIG_BODY_LABEL}},
            {"NotStatement": {"Statement": path_starts_with(UPLOAD_PATH)}}]}},
        "Action": {"Count": {}} if mode == "count" else {"Block": {}},
        "VisibilityConfig": visibility("big-body-outside-uploads"),
    }


def build(mode, fix_uploads):
    rules = [
        managed("ip-reputation", 10, "AWSManagedRulesAmazonIpReputationList", mode),
        rate_limit_login(mode),
        managed("known-bad-inputs", 30, "AWSManagedRulesKnownBadInputsRuleSet", mode),
        managed("sql-injection", 35, "AWSManagedRulesSQLiRuleSet", mode),
        managed("core-rule-set", 40, "AWSManagedRulesCommonRuleSet", mode,
                count_rules=["SizeRestrictions_BODY"] if fix_uploads else ()),
    ]
    if fix_uploads:
        rules.append(block_big_bodies_except_uploads(mode))
    return rules


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--mode", choices=["count", "block"], required=True)
    parser.add_argument("--fix-uploads", action="store_true")
    args = parser.parse_args()
    print(json.dumps(build(args.mode, args.fix_uploads), indent=2))
