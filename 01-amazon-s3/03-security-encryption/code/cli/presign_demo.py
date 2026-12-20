#!/usr/bin/env python3
"""Presigned URLs for ShopFast (boto3).

  get : let a customer download ONE invoice for N seconds
  put : let a seller upload ONE photo to an exact key, with a fixed Content-Type

Usage:
  python3 presign_demo.py get --bucket <BUCKET> --key invoices/2026/12/invoice-1042.pdf --expires 900
  python3 presign_demo.py put --bucket <BUCKET> --key images/uploads/S-778/front.jpg --content-type image/jpeg
  python3 presign_demo.py selftest     # offline: signs with fake credentials, checks the URL shape

The URL is signed with YOUR current credentials (SSO / role). It stops working when it expires
OR when those credentials expire OR when your permission is removed, whichever comes first.
"""
import argparse
import os
import sys
from urllib.parse import parse_qs, urlparse

MAX_EXPIRES = 7 * 24 * 3600  # SigV4 limit: 7 days


def client(region):
    import boto3
    from botocore.config import Config
    # SigV4 + regional virtual-hosted endpoint, so URLs work right after bucket creation
    return boto3.client("s3", region_name=region,
                        endpoint_url=f"https://s3.{region}.amazonaws.com",
                        config=Config(signature_version="s3v4", s3={"addressing_style": "virtual"}))


def presign(s3, action, bucket, key, expires, content_type=None):
    if not 1 <= expires <= MAX_EXPIRES:
        raise ValueError("expires must be between 1 second and 7 days")
    params = {"Bucket": bucket, "Key": key}
    if action == "put":
        # The uploader MUST send the same Content-Type header, or S3 rejects the signature.
        params["ContentType"] = content_type or "application/octet-stream"
        return s3.generate_presigned_url("put_object", Params=params, ExpiresIn=expires)
    params["ResponseContentDisposition"] = f'attachment; filename="{os.path.basename(key)}"'
    return s3.generate_presigned_url("get_object", Params=params, ExpiresIn=expires)


def selftest():
    os.environ.setdefault("AWS_ACCESS_KEY_ID", "AKIAEXAMPLEEXAMPLE00")       # fake, offline only
    os.environ.setdefault("AWS_SECRET_ACCESS_KEY", "fake/secret/for/selftest/only/000000000")
    s3 = client("ap-south-1")
    url = presign(s3, "get", "shopfast-lab41-123456789012-ab12", "invoices/inv-1042.pdf", 900)
    u = urlparse(url)
    q = parse_qs(u.query)
    assert u.scheme == "https", url
    assert u.netloc == "shopfast-lab41-123456789012-ab12.s3.ap-south-1.amazonaws.com", u.netloc
    assert q["X-Amz-Expires"] == ["900"] and q["X-Amz-Algorithm"] == ["AWS4-HMAC-SHA256"]
    put = presign(s3, "put", "shopfast-lab41-123456789012-ab12", "images/uploads/a.jpg", 300, "image/jpeg")
    assert "content-type" in parse_qs(urlparse(put).query)["X-Amz-SignedHeaders"][0]
    try:
        presign(s3, "get", "b", "k", MAX_EXPIRES + 1)
        raise AssertionError("should reject > 7 days")
    except ValueError:
        pass
    print("selftest OK")


def main(argv):
    if argv and argv[0] == "selftest":
        selftest()
        return 0
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("action", choices=["get", "put"])
    p.add_argument("--bucket", required=True)
    p.add_argument("--key", required=True)
    p.add_argument("--expires", type=int, default=900, help="seconds (default 900 = 15 min)")
    p.add_argument("--content-type", help="PUT only, e.g. image/jpeg")
    p.add_argument("--region", default=os.environ.get("AWS_REGION", "ap-south-1"))
    a = p.parse_args(argv)
    print(presign(client(a.region), a.action, a.bucket, a.key, a.expires, a.content_type))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
