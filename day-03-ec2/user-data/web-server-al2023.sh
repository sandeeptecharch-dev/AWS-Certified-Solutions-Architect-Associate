#!/bin/bash
# Day 3 - User data: turn a fresh Amazon Linux 2023 instance into a web server.
# City analogy: the checklist you leave for the valet. It runs ONCE, on the
# first boot only, as root (no sudo needed).
# Paste into: Launch instance -> Advanced details -> User data
# Log on the instance: /var/log/cloud-init-output.log
set -euxo pipefail

# 1. Install and start Apache (httpd). AL2023 uses dnf, not yum.
dnf update -y
dnf install -y httpd
systemctl enable --now httpd

# 2. Ask the instance metadata service (IMDSv2) who we are.
TOKEN=$(curl -sX PUT "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
md() { curl -s -H "X-aws-ec2-metadata-token: $TOKEN" "http://169.254.169.254/latest/meta-data/$1"; }

ID=$(md instance-id)
TYPE=$(md instance-type)
AZ=$(md placement/availability-zone)
AMI=$(md ami-id)

# 3. Write the home page.
cat > /var/www/html/index.html <<HTML
<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>AWS City - EC2</title>
<style>body{font-family:sans-serif;background:#0b1a33;color:#E8EEF7;padding:40px}
b{color:#FF9F1C}td{padding:6px 14px}</style></head>
<body>
<h1>🚗 Hello from the AWS City car rental garage</h1>
<table>
<tr><td>Instance ID</td><td><b>$ID</b></td></tr>
<tr><td>Instance type</td><td><b>$TYPE</b></td></tr>
<tr><td>Availability Zone</td><td><b>$AZ</b></td></tr>
<tr><td>Launched from AMI</td><td><b>$AMI</b></td></tr>
<tr><td>Page written at</td><td><b>$(date -u '+%Y-%m-%d %H:%M:%S UTC')</b></td></tr>
<tr><td>Written by</td><td><b>user data (web-server-al2023.sh)</b></td></tr>
</table>
</body></html>
HTML

echo "Day 3 user data finished at $(date -u)"
