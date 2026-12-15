#!/usr/bin/env bash
# Day 4 - Run INSIDE a lab car (EC2 Instance Connect) to open the shared warehouse.
# Installs the EFS mount helper, mounts with TLS at /mnt/warehouse, and writes a note
# saying which car and AZ wrote it.
# Usage: bash mount-efs.sh fs-0123456789abcdef0
# (Paste this file into the Instance Connect terminal with: cat > mount-efs.sh, paste, Ctrl-D)
set -euo pipefail
FS=${1:?give the file system id, e.g. fs-0123456789abcdef0}
sudo dnf install -y -q amazon-efs-utils
sudo mkdir -p /mnt/warehouse
mountpoint -q /mnt/warehouse || sudo mount -t efs -o tls "$FS":/ /mnt/warehouse
TOKEN=$(curl -sX PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
md() { curl -s -H "X-aws-ec2-metadata-token: $TOKEN" "http://169.254.169.254/latest/meta-data/$1"; }
ME="$(md tags/instance/Name 2>/dev/null || md instance-id) in $(md placement/availability-zone)"
echo "$(date -u +%H:%M:%S) hello from $ME" | sudo tee -a /mnt/warehouse/guestbook.txt >/dev/null
echo "Mounted $FS at /mnt/warehouse. Guestbook so far:"
cat /mnt/warehouse/guestbook.txt
df -hT /mnt/warehouse
