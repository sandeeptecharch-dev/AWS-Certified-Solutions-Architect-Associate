#!/usr/bin/env python3
"""Show every Site-to-Site VPN in a Region and flag risky setups. READ-ONLY, FREE (Describe calls only).

For each VPN connection: target (VGW or TGW), routing (static/BGP), both tunnels' state, and warnings:
  - only one tunnel UP (you are one maintenance event away from an outage)
  - static routing on a TGW (no ECMP, slower failover)
  - tunnels DOWN for both (expected in the lab: no router at the customer gateway)
  - no CloudWatch alarm on TunnelState for a tunnel

Usage:  python3 vpn_status.py [--region ap-south-1] [--vpn vpn-0abc...]
Needs:  pip install boto3 ; credentials with ec2:Describe* and cloudwatch:DescribeAlarms
"""
import argparse

import boto3

HOURLY = {"standard": 0.05, "large": 0.60}  # ap-south-1 list prices per VPN connection-hour


def alarmed_tunnels(cw, vpn_id: str) -> set[str]:
    """Outside IPs that have a TunnelState alarm."""
    ips = set()
    for page in cw.get_paginator("describe_alarms").paginate(AlarmTypes=["MetricAlarm"]):
        for a in page["MetricAlarms"]:
            if a.get("Namespace") != "AWS/VPN" or a.get("MetricName") != "TunnelState":
                continue
            dims = {d["Name"]: d["Value"] for d in a.get("Dimensions", [])}
            if dims.get("VpnId") == vpn_id and "TunnelIpAddress" in dims:
                ips.add(dims["TunnelIpAddress"])
    return ips


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--region", default="ap-south-1")
    ap.add_argument("--vpn", help="only this VPN connection ID")
    a = ap.parse_args()
    ec2 = boto3.client("ec2", region_name=a.region)
    cw = boto3.client("cloudwatch", region_name=a.region)

    kwargs = {"VpnConnectionIds": [a.vpn]} if a.vpn else {}
    vpns = [v for v in ec2.describe_vpn_connections(**kwargs)["VpnConnections"] if v["State"] != "deleted"]
    if not vpns:
        print(f"No VPN connections in {a.region}.")
        return

    for v in vpns:
        target = v.get("TransitGatewayId") or v.get("VpnGatewayId") or "none"
        static = v.get("Options", {}).get("StaticRoutesOnly", False)
        bw = v.get("Options", {}).get("TunnelBandwidth", "standard")
        name = next((t["Value"] for t in v.get("Tags", []) if t["Key"] == "Name"), "")
        tunnels = v.get("VgwTelemetry", [])
        up = [t for t in tunnels if t["Status"] == "UP"]
        alarms = alarmed_tunnels(cw, v["VpnConnectionId"])

        print(f"\n== {v['VpnConnectionId']} {name}  state={v['State']}  target={target}  "
              f"routing={'static' if static else 'BGP'}  bandwidth={bw}  ~${HOURLY.get(bw, 0.05)}/h")
        for t in tunnels:
            mark = "🟢" if t["Status"] == "UP" else "🔴"
            alarm = "alarm ✅" if t["OutsideIpAddress"] in alarms else "alarm ❌"
            print(f"   {mark} {t['OutsideIpAddress']:15} {t['Status']:4}  routes={t.get('AcceptedRouteCount', 0)}  "
                  f"{alarm}  {t.get('StatusMessage', '')}")

        if len(up) == 1:
            print("   ⚠️  Only ONE tunnel is UP. Configure the second tunnel on the router before AWS maintenance does it for you.")
        if not up:
            print("   ℹ️  Both tunnels DOWN. In the lab this is expected (no IPsec device at the customer gateway IP).")
        if static and target.startswith("tgw-"):
            print("   ⚠️  Static routing on a Transit Gateway: no ECMP and slower failover. Prefer BGP.")
        if len(alarms) < len(tunnels):
            print("   ⚠️  Not every tunnel has a TunnelState alarm.")


if __name__ == "__main__":
    main()
