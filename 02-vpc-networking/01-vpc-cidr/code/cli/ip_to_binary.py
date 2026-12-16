#!/usr/bin/env python3
"""Show an IPv4 address as 4 octets in binary, and split it into network + host bits.
Runs locally, free.

  python3 ip_to_binary.py 192.168.1.10
  python3 ip_to_binary.py 192.168.1.10/16
"""
import ipaddress
import sys

arg = sys.argv[1] if len(sys.argv) > 1 else "192.168.1.10/16"
iface = ipaddress.ip_interface(arg if "/" in arg else arg + "/32")
ip, prefix = iface.ip, iface.network.prefixlen
octets = str(ip).split(".")
bins = [format(int(o), "08b") for o in octets]

print(f"Address : {ip}")
print("Octets  : " + "  ".join(f"{o:>8}" for o in octets))
print("Binary  : " + "  ".join(bins))
if "/" in arg:
    bits = "".join(bins)
    net, host = bits[:prefix], bits[prefix:]
    print(f"Prefix  : /{prefix}")
    print(f"Network : {net}  ({prefix} bits, fixed)")
    print(f"Host    : {host}  ({32 - prefix} bits, free -> {2 ** (32 - prefix):,} addresses)")
    print(f"Network address: {iface.network.network_address}   Host part of this IP: {int(ip) - int(iface.network.network_address)}")
