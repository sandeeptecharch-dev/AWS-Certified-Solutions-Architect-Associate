#!/usr/bin/env bash
# Lab 3 Part A: download the router configuration AWS generates (free).
# ⚠️ The file contains the tunnels' PRE-SHARED KEYS. Treat it as a secret: never commit it, delete it after the lab.
set -euo pipefail
export AWS_REGION="${AWS_REGION:-ap-south-1}"
# shellcheck disable=SC1090
source "$(dirname "$0")/.lab293.env"
OUT="$(dirname "$0")/vpn-config-$VPN.txt"

# Pick the "Generic" vendor template (IDs differ per account/Region, so look it up)
TYPE=$(aws ec2 get-vpn-connection-device-types \
  --query 'VpnConnectionDeviceTypes[?Vendor==`Generic`] | [0].VpnConnectionDeviceTypeId' --output text)
aws ec2 get-vpn-connection-device-sample-configuration --vpn-connection-id "$VPN" \
  --vpn-connection-device-type-id "$TYPE" --internet-key-exchange-version ikev2 \
  --query VpnConnectionDeviceSampleConfiguration --output text > "$OUT"
chmod 600 "$OUT"
echo "Saved $OUT (chmod 600). Look for: 'Outside IP Addresses', 'Inside IP Addresses', 'BGP Configuration Options'."
grep -nE "Virtual Private Gateway|Customer Gateway|Inside IP|Neighbor IP|ASN" "$OUT" | head -20 || true
