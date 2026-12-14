#!/usr/bin/env python3
"""Day 2 - Pick up a visitor badge (assume a role) and try some doors.

City analogy: you walk to the front desk, the desk checks the guest list
(trust policy) and prints you a badge that expires (temporary credentials
from STS). Then you try three doors:

  1. ec2:DescribeRegions   -> allowed       (ReadOnlyAccess opens it)
  2. ec2:DescribeInstances -> explicit deny (inline Deny beats the Allow)
  3. iam:CreateUser        -> implicit deny (no policy ever allowed it)

Usage:
    python3 assume_role_demo.py                 # uses CityVisitorRole
    python3 assume_role_demo.py MyOtherRole --region ap-south-1

Needs: boto3 (pre-installed in AWS CloudShell), and you must be signed in
as an IAM user or role, not root. Create the role first with
create-demo-role.sh. Free: only read calls are made.
"""
import argparse
import time

import boto3
from botocore.exceptions import ClientError


def try_door(label, call):
    try:
        call()
        print(f"  OPEN    {label}")
    except ClientError as err:
        code = err.response["Error"]["Code"]
        msg = err.response["Error"]["Message"]
        kind = "explicit deny" if "explicit deny" in msg else "implicit deny (no Allow)"
        print(f"  SHUT    {label}  -> {code}: {kind}")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("role", nargs="?", default="CityVisitorRole")
    parser.add_argument("--region", default=None, help="Region for EC2 calls")
    args = parser.parse_args()

    sts = boto3.client("sts")
    me = sts.get_caller_identity()
    print(f"Before: {me['Arn']}")
    role_arn = f"arn:aws:iam::{me['Account']}:role/{args.role}"

    creds = None
    for attempt in range(5):  # new roles can take a few seconds to be usable
        try:
            creds = sts.assume_role(
                RoleArn=role_arn,
                RoleSessionName="day2-visitor",
                DurationSeconds=900,  # 15 minutes, the minimum
            )["Credentials"]
            break
        except ClientError as err:
            if attempt == 4:
                raise SystemExit(f"Could not assume {role_arn}: {err}")
            print("  role not ready yet, retrying in 5 s ...")
            time.sleep(5)

    print(f"Badge expires at: {creds['Expiration']}")
    print(f"Temporary key id starts with: {creds['AccessKeyId'][:4]} "
          "(ASIA = temporary, AKIA = long-term)")

    badge = boto3.Session(
        aws_access_key_id=creds["AccessKeyId"],
        aws_secret_access_key=creds["SecretAccessKey"],
        aws_session_token=creds["SessionToken"],
        region_name=args.region or boto3.Session().region_name or "us-east-1",
    )
    print(f"After:  {badge.client('sts').get_caller_identity()['Arn']}\n")

    ec2 = badge.client("ec2")
    iam = badge.client("iam")
    print("Trying doors with the badge:")
    try_door("ec2:DescribeRegions", lambda: ec2.describe_regions())
    try_door("ec2:DescribeInstances", lambda: ec2.describe_instances())
    try_door("iam:CreateUser", lambda: iam.create_user(UserName="should-not-exist"))


if __name__ == "__main__":
    main()
