# Terraform: AWS Client VPN for ShopFast staff (reference)

**Level:** Advanced · **Cost:** 💰 $0.15/hour per association (2 = ~$219/month) + $0.05/hour per connected user.

> ⚠️ **Reference code.** Checked offline with `terraform validate` (Terraform 1.17, AWS provider 6.x). **Never deployed**: it needs an ACM server certificate, an IAM SAML provider from IAM Identity Center/Okta, and real group IDs.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state, default tags |
| `variables.tf` | VPC, association subnets, client CIDR (/12–/22), certificate, SAML provider, group → CIDR rules, routes, ports |
| `main.tf` | Log group, least-privilege SG, endpoint (SAML, split tunnel, 8 h sessions, banner, logs), associations, group authorization rules, routes, auth-failure alarm |
| `outputs.tf` | Endpoint ID, DNS name, portal URL, fixed monthly cost |

Before you apply in a real account:
1. Import a server certificate into ACM (`ap-south-1`).
2. In IAM Identity Center add the "AWS Client VPN" application; create the IAM SAML provider from its metadata.
3. Copy group IDs into `authorization_rules`. Check that `client_cidr` doesn't overlap any VPC, the warehouse (172.20.0.0/16) or common home Wi-Fi ranges (192.168.0.0/16).
