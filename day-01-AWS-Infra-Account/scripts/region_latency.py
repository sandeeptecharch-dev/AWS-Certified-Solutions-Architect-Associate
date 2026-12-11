#!/usr/bin/env python3
"""Day 1 - Which AWS Region is fastest from where you are?

City analogy: before opening a shop, time how long it takes to drive to
each city. The shortest drive wins (the "L" for Latency in LDDPS).

The script opens a secure (TLS) connection to each Region's public EC2
endpoint and times it. No AWS account or credentials are needed, and it
uses only the Python standard library.

Usage:
    python3 region_latency.py              # test the default list
    python3 region_latency.py ap-south-1 eu-west-2 us-east-1
    python3 region_latency.py --tries 5
"""
import argparse
import socket
import ssl
import statistics
import time

DEFAULT_REGIONS = {
    "us-east-1": "US East (N. Virginia)",
    "us-west-2": "US West (Oregon)",
    "ca-central-1": "Canada (Central)",
    "sa-east-1": "South America (Sao Paulo)",
    "eu-west-1": "Europe (Ireland)",
    "eu-west-2": "Europe (London)",
    "eu-central-1": "Europe (Frankfurt)",
    "me-central-1": "Middle East (UAE)",
    "af-south-1": "Africa (Cape Town)",
    "ap-south-1": "Asia Pacific (Mumbai)",
    "ap-south-2": "Asia Pacific (Hyderabad)",
    "ap-southeast-1": "Asia Pacific (Singapore)",
    "ap-southeast-2": "Asia Pacific (Sydney)",
    "ap-northeast-1": "Asia Pacific (Tokyo)",
}


def time_connect(host: str, timeout: float = 5.0) -> float:
    """Return milliseconds to open a TCP + TLS connection to host:443."""
    ctx = ssl.create_default_context()
    start = time.perf_counter()
    with socket.create_connection((host, 443), timeout=timeout) as sock:
        with ctx.wrap_socket(sock, server_hostname=host):
            pass
    return (time.perf_counter() - start) * 1000


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("regions", nargs="*", help="Region codes to test")
    parser.add_argument("--tries", type=int, default=3, help="attempts per Region (default 3)")
    args = parser.parse_args()

    regions = args.regions or list(DEFAULT_REGIONS)
    results = []
    print(f"Testing {len(regions)} Regions, {args.tries} tries each...\n")

    for region in regions:
        host = f"ec2.{region}.amazonaws.com"
        samples = []
        for _ in range(args.tries):
            try:
                samples.append(time_connect(host))
            except OSError:
                pass
        if samples:
            results.append((statistics.median(samples), region))
        else:
            print(f"  {region:<16} unreachable (skipped)")

    results.sort()
    print(f"{'RANK':<5} {'REGION':<16} {'NAME':<28} {'MEDIAN ms':>9}")
    for rank, (ms, region) in enumerate(results, 1):
        name = DEFAULT_REGIONS.get(region, "")
        bar = "#" * max(1, int(ms / 20))
        print(f"{rank:<5} {region:<16} {name:<28} {ms:9.0f}  {bar}")

    if results:
        best = results[0][1]
        print(f"\nFastest from here: {best}. Now check the other four factors:")
        print("Data residency, Disaster recovery, Pricing, Service availability.")


if __name__ == "__main__":
    main()
