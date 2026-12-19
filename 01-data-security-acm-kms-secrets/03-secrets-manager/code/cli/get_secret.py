#!/usr/bin/env python3
"""How an app should read a secret: IAM role credentials, an in-memory cache, refresh on auth failure.

Usage:
  python3 get_secret.py --secret-id lab/orders/aurora            # real call (needs boto3 + an IAM role/SSO)
  python3 get_secret.py --sample sample-secret.json --calls 1000 # offline: shows how caching cuts API calls
The password is always printed masked.
"""
import argparse
import json
import os
import time


class CachedSecret:
    """Tiny TTL cache. In production use the official AWS Secrets Manager caching library
    (aws-secretsmanager-caching for Python/Java/Go/.NET) or the Lambda extension."""

    def __init__(self, fetch, ttl_seconds=600):
        self.fetch, self.ttl = fetch, ttl_seconds
        self.value, self.expires, self.api_calls = None, 0.0, 0

    def get(self, force=False):
        if force or self.value is None or time.monotonic() > self.expires:
            self.value = json.loads(self.fetch())
            self.expires = time.monotonic() + self.ttl
            self.api_calls += 1
        return self.value

    def on_auth_failure(self):
        """Call this when the DB says 'password authentication failed': the secret was rotated."""
        return self.get(force=True)


def mask(v):
    return v[:2] + "*" * max(len(v) - 4, 4) + v[-2:] if len(v) > 6 else "******"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--secret-id", default=os.environ.get("SECRET_ID", "lab/orders/aurora"))
    ap.add_argument("--region", default=os.environ.get("AWS_REGION", "ap-south-1"))
    ap.add_argument("--ttl", type=int, default=600, help="cache TTL in seconds (default 10 minutes)")
    ap.add_argument("--sample", help="offline: read the secret JSON from this file instead of AWS")
    ap.add_argument("--calls", type=int, default=1, help="simulate this many requests needing the secret")
    a = ap.parse_args()

    if a.sample:
        fetch = lambda: open(a.sample).read()
    else:
        import boto3

        sm = boto3.client("secretsmanager", region_name=a.region)
        fetch = lambda: sm.get_secret_value(SecretId=a.secret_id)["SecretString"]

    cache = CachedSecret(fetch, a.ttl)
    for _ in range(a.calls):
        creds = cache.get()
    shown = {k: (mask(str(v)) if "pass" in k.lower() or "secret" in k.lower() else v) for k, v in creds.items()}
    print(json.dumps(shown, indent=2))
    if a.calls > 1:
        cost_no_cache = a.calls * 0.05 / 10_000
        print(f"{a.calls} requests -> {cache.api_calls} GetSecretValue call(s) thanks to the cache "
              f"(without cache: {a.calls} calls = ${cost_no_cache:.4f})")


if __name__ == "__main__":
    main()
