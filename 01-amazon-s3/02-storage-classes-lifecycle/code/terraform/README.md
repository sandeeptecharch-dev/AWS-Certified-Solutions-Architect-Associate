# Terraform: ShopFast storage classes and lifecycle rules

**Level:** Intermediate → Advanced · **Cost:** rules are free; 💰 transitions $0.01-0.07 per 1,000 objects; storage from $0.025 (Standard) down to ~$0.002 (Deep Archive) per GB-month in Mumbai.

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `main.tf` | Data bucket (versioned, private), 4 lifecycle rules (logs waterfall, invoices, image old versions, abort-MPU + delete markers), optional Intelligent-Tiering archive tiers, Storage Class Analysis on `invoices/` |
| `variables.tf` | Log retention, old versions to keep, archive tier switch |
| `outputs.tf` | Bucket name, rule IDs, upload hint |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan      # read every expiration: lifecycle deletes are permanent
terraform apply
terraform destroy   # 🧹 lab only
```

> ⚠️ `expiration` deletes data. Review lifecycle changes in a pull request like any other code.
