# Terraform: ShopFast invoices bucket (SSE-KMS, strict policy, finance access point)

**Level:** Advanced · **Cost:** bucket, policy and access point $0; 💰 KMS $0.03 per 10,000 requests (Bucket Key on) + the key's $1/month (from lesson 11.1).

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `main.tf` | Invoices bucket: ACLs off, BPA, versioning, SSE-KMS + Bucket Key; bucket policy (TLS only, right KMS key only, deny everyone but listed roles, delegate to own access points); finance access point + policy (read `invoices/` only) |
| `variables.tf` | KMS key ARN, writer / reader / finance / admin role ARNs |
| `outputs.tf` | Bucket name, finance access point alias |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars   # real role ARNs
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
terraform destroy   # 🧹 lab only
```

> ⚠️ **Don't lock yourself out.** `DenyEveryoneElse` blocks object access for every role not listed, including admins. Keep a break-glass role in `admin_role_arns` (wildcards like `*AdministratorAccess*` work with `ArnNotLike`). The account root can always delete the bucket policy.
> ⚠️ The KMS key policy must allow the same roles (`kms:GenerateDataKey` to write, `kms:Decrypt` to read), see 11.1.
