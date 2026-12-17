# Terraform: Site-to-Site VPN (warehouse → Transit Gateway)

**Level:** Advanced · **Cost:** 💰 ~$0.19/hour (VPN $0.05 + 2 TGW attachments × $0.07). `tunnel_bandwidth = "large"` makes the VPN $0.60/hour. Destroy the same day.

> Checked offline with `terraform validate` (Terraform 1.17, AWS provider 6.x). Not yet applied to a live account. Without a real IPsec router at `customer_gateway_ip`, both tunnels stay **DOWN** and the alarms fire: that is the expected lab result.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state, default tags |
| `variables.tf` | VPC CIDR, TGW ASN, **customer gateway public IP** (validated), ASN 65020, on-prem CIDR, tunnel bandwidth |
| `main.tf` | Prod VPC (app + TGW subnets in 2 AZs), TGW (ECMP on, defaults off), CGW, BGP VPN with IKEv2/AES-256/SHA-256/DH14, PSKs in Secrets Manager, tunnel logs, `rt-prod` / `rt-onprem`, VPC route to 172.20.0.0/16, stock-sync SG, `TunnelState` alarms |
| `outputs.tf` | Tunnel IPs, inside CIDRs, status command, cost |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
# put your public IP in terraform.tfvars: curl -s https://checkip.amazonaws.com
terraform init -backend-config=backend.hcl
terraform apply
terraform output -raw status_command | bash   # expect: DOWN DOWN
terraform destroy                             # 🧹
```

**Stretch (untested):** run strongSwan on a Linux box behind that public IP, use the downloaded "Generic"/"Strongswan" config, and watch the tunnels go UP and `172.20.0.0/16` appear in `rt-prod`.
