#!/bin/bash
# Day 3 - User data for instances launched from the GOLDEN AMI (Lab 4).
# City analogy: the car left the factory with everything fitted (httpd is
# already baked in). The valet only adjusts the seat: write this car's own
# details on the home page. No dnf install, so boot is fast.
set -euo pipefail

TOKEN=$(curl -sX PUT "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
md() { curl -s -H "X-aws-ec2-metadata-token: $TOKEN" "http://169.254.169.254/latest/meta-data/$1"; }

cat > /var/www/html/index.html <<HTML
<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>AWS City - Golden AMI</title>
<style>body{font-family:sans-serif;background:#0b1a33;color:#E8EEF7;padding:40px}
b{color:#FF9F1C}td{padding:6px 14px}</style></head>
<body>
<h1>✨ Built from the golden AMI</h1>
<table>
<tr><td>Instance ID</td><td><b>$(md instance-id)</b></td></tr>
<tr><td>Instance type</td><td><b>$(md instance-type)</b></td></tr>
<tr><td>Availability Zone</td><td><b>$(md placement/availability-zone)</b></td></tr>
<tr><td>Launched from AMI</td><td><b>$(md ami-id)</b></td></tr>
<tr><td>Page written at</td><td><b>$(date -u '+%Y-%m-%d %H:%M:%S UTC')</b></td></tr>
<tr><td>Written by</td><td><b>user data (golden-boot.sh), httpd was baked in</b></td></tr>
</table>
</body></html>
HTML

# httpd is already enabled in the AMI; make sure it is up.
systemctl start httpd
