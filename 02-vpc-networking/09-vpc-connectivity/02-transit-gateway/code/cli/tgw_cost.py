#!/usr/bin/env python3
"""Compare VPC peering (full mesh) vs Transit Gateway for N VPCs. OFFLINE, FREE (no AWS calls).

Prices: ap-south-1 list prices from the AWS price list API (December 2026). Check the pricing pages before you decide.
  TGW: $0.07 per attachment-hour + $0.02 per GB processed
  Peering: no hourly fee; $0.01 per GB in each direction when traffic crosses AZs (same AZ ID = free)

Usage:  python3 tgw_cost.py --vpcs 20 --tb-per-month 30 [--cross-az-share 0.6] [--extra-attachments 2]
"""
import argparse

HOURS = 730
TGW_ATTACH_HOUR = 0.07
TGW_PER_GB = 0.02
PEER_CROSS_AZ_PER_GB_EACH_WAY = 0.01


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--vpcs", type=int, required=True, help="number of VPCs")
    ap.add_argument("--tb-per-month", type=float, required=True, help="VPC-to-VPC traffic per month in TB")
    ap.add_argument("--cross-az-share", type=float, default=0.6, help="share of traffic that crosses AZs (0-1)")
    ap.add_argument("--extra-attachments", type=int, default=0, help="VPN / DX gateway / peering attachments on the TGW")
    a = ap.parse_args()

    gb = a.tb_per_month * 1000
    mesh = a.vpcs * (a.vpcs - 1) // 2
    peer_data = gb * a.cross_az_share * PEER_CROSS_AZ_PER_GB_EACH_WAY * 2
    attachments = a.vpcs + a.extra_attachments
    tgw_hours = attachments * TGW_ATTACH_HOUR * HOURS
    tgw_data = gb * TGW_PER_GB
    # TGW traffic also pays cross-AZ data transfer when it crosses AZs; same as peering, so add it to both
    tgw_total = tgw_hours + tgw_data + peer_data

    print(f"VPCs: {a.vpcs}   traffic: {a.tb_per_month} TB/month   cross-AZ share: {a.cross_az_share:.0%}\n")
    print(f"{'':28}{'Peering (full mesh)':>22}{'Transit Gateway':>20}")
    print(f"{'Connections to manage':28}{mesh:>22}{attachments:>20}")
    print(f"{'Route entries (approx.)':28}{mesh * 2:>22}{a.vpcs:>20}")
    print(f"{'Hourly charges / month':28}{'$0':>22}{f'${tgw_hours:,.0f}':>20}")
    print(f"{'Data charges / month':28}{f'${peer_data:,.0f}':>22}{f'${tgw_data + peer_data:,.0f}':>20}")
    print(f"{'TOTAL / month':28}{f'${peer_data:,.0f}':>22}{f'${tgw_total:,.0f}':>20}")
    print()
    if a.vpcs <= 3:
        print("💡 Few VPCs: peering is simpler AND cheaper. Use TGW only if you need transit (VPN/DX for all VPCs).")
    elif a.vpcs >= 10:
        print("💡 Many VPCs: TGW costs more in AWS fees, but saves hundreds of peerings and routes.")
        print("   Keep one or two very heavy VPC pairs on direct peering to avoid the $0.02/GB.")
    else:
        print("💡 Middle ground: count the engineering time of managing the mesh, not just the bill.")


if __name__ == "__main__":
    main()
