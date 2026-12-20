# Terraform: ShopFast baseline S3 bucket

**Level:** Intermediate · **Cost:** an empty bucket is free; 💰 $0.025/GB-month (Standard, Mumbai) + requests once you store data.

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables-common.tf` | Region and tag inputs (same in every 4.1 example) |
| `variables.tf` | Bucket purpose, optional KMS key, versioning, multipart cleanup days |
| `main.tf` | Bucket (name = project-env-purpose-account-region), ACLs off, Block Public Access, SSE-S3 or SSE-KMS + Bucket Key, versioning, abort-multipart rule, TLS-only policy |
| `outputs.tf` | Bucket name, ARN, regional domain name |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
terraform destroy   # 🧹 lab only (force_destroy = true deletes all objects too)
```

> Copy this file set as the starting point for every new ShopFast bucket. The other 4.1 examples build on the same settings.
