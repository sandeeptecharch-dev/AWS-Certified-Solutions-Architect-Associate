#!/usr/bin/env python3
"""Compare monthly AWS cost of Site-to-Site VPN vs Direct Connect for hybrid traffic. OFFLINE, FREE.

All traffic goes through a Transit Gateway (the ShopFast design), so both options pay TGW fees.
Prices: ap-south-1 list prices from the AWS price list API (December 2026). They change: check
https://aws.amazon.com/vpn/pricing/ and https://aws.amazon.com/directconnect/pricing/ before deciding.
Telecom circuits, colocation cross-connects and router hardware are NOT included (often the biggest DX cost).

Usage:  python3 hybrid_cost.py --gb-out 20000 [--dx-ports 2] [--dx-speed 1G] [--dx-dto 0.045] [--vpn-connections 2]
"""
import argparse

HOURS = 730
VPN_HOUR = 0.05            # per VPN connection-hour (standard tunnels)
TGW_ATTACH_HOUR = 0.07     # per attachment-hour
TGW_PER_GB = 0.02          # data processed by the TGW
DX_PORT_HOUR = {"1G": 0.30, "10G": 2.25, "100G": 22.50, "hosted-500M": 0.20, "hosted-1G": 0.33}
# Internet data transfer out of ap-south-1 (tiered, per GB)
INTERNET_TIERS = [(10_240, 0.1093), (40_960, 0.085), (102_400, 0.082), (float("inf"), 0.08)]


def internet_out(gb: float) -> float:
    """Tiered internet data-out cost for one month."""
    cost, left = 0.0, gb
    for size, price in INTERNET_TIERS:
        use = min(left, size)
        cost += use * price
        left -= use
        if left <= 0:
            break
    return cost


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--gb-out", type=float, required=True, help="GB per month from AWS to on-prem (data in is free)")
    ap.add_argument("--vpn-connections", type=int, default=2, help="VPN connections (2 routers = 2)")
    ap.add_argument("--dx-ports", type=int, default=2, help="DX connections (2 locations = high resiliency)")
    ap.add_argument("--dx-speed", choices=DX_PORT_HOUR, default="1G")
    ap.add_argument("--dx-dto", type=float, default=0.045, help="DX data-out $/GB at your DX location (Mumbai sites: ~0.045)")
    ap.add_argument("--no-vpn-backup", action="store_true", help="DX design without a backup VPN")
    a = ap.parse_args()

    tgw_data = a.gb_out * TGW_PER_GB

    vpn = {
        "VPN connection-hours": a.vpn_connections * VPN_HOUR * HOURS,
        "TGW VPN attachments": a.vpn_connections * TGW_ATTACH_HOUR * HOURS,
        "Internet data out (tiered)": internet_out(a.gb_out),
        "TGW data processing": tgw_data,
    }
    backup = 0 if a.no_vpn_backup else 1
    dx = {
        f"DX ports ({a.dx_ports} x {a.dx_speed})": a.dx_ports * DX_PORT_HOUR[a.dx_speed] * HOURS,
        "TGW DX gateway attachment": TGW_ATTACH_HOUR * HOURS,
        "DX data out": a.gb_out * a.dx_dto,
        "TGW data processing": tgw_data,
        "Backup VPN + its attachment": backup * (VPN_HOUR + TGW_ATTACH_HOUR) * HOURS,
    }

    def show(title: str, items: dict) -> float:
        print(f"\n{title}")
        for k, v in items.items():
            print(f"  {k:32} ${v:>10,.0f}")
        total = sum(items.values())
        print(f"  {'TOTAL / month':32} ${total:>10,.0f}")
        return total

    print(f"Hybrid traffic AWS -> on-prem: {a.gb_out:,.0f} GB/month (ap-south-1)")
    t_vpn = show("Option A: Site-to-Site VPN on TGW", vpn)
    t_dx = show("Option B: Direct Connect on TGW", dx)
    print()
    cheaper = "Direct Connect" if t_dx < t_vpn else "VPN"
    print(f"💡 Cheaper in AWS fees: {cheaper} (difference ${abs(t_vpn - t_dx):,.0f}/month).")
    print("   Add telecom circuit + cross-connect costs to DX. Choose DX for steady bandwidth and low jitter,")
    print("   not only for price. Keep a VPN as the DX backup either way.")


if __name__ == "__main__":
    main()
