# Terraform: ShopFast NACLs per tier (public / app / data)

**Level:** Intermediate → Advanced · **Cost:** **free** (VPC, subnets, NACLs).

> Checked offline with `terraform validate` (Terraform 1.17, AWS provider 6.x). Not yet applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | `subnets` (per-AZ CIDRs from lesson 2.3), `data_ports`, `blocked_cidrs` (deny list) |
| `main.tf` | VPC, 9 subnets, 3 NACLs, every rule from one list, associations created **after** the rules |
| `outputs.tf` | NACL IDs, rule counts vs quota, readable rule table |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan
terraform output rules_readable     # after apply: review the order top-down, first match wins
terraform destroy                   # 🧹
```

What the rules do:

| NACL | Inbound | Outbound |
|---|---|---|
| public | deny list (10–19) · 443, 80 from anywhere · 1024–65535 replies · all from the VPC | 1024–65535 to anywhere · 443 (NAT) · all to the VPC |
| app | app port from public subnets · 1024–65535 replies | 443 out · data ports to data subnets · 1024–65535 to public subnets |
| data | data ports from app subnets only | 1024–65535 to app subnets only |

The data NACL has **no path to or from the internet**, even if someone later adds a wide SG rule.
