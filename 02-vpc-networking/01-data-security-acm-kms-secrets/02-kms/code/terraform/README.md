# Terraform: ShopFast data key (KMS) + SSE-KMS invoices bucket

**Level:** Intermediate → Advanced · **Cost:** 💰 $1/month per key (billed hourly, free while pending deletion) + $0.03 per 10,000 requests (20,000 free/month). S3: a few cents for a lab.

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | Admin and user role ARNs, `kms:ViaService` list, rotation period, deletion window, multi-Region switch |
| `main.tf` | Key policy (root, admins without decrypt, users via services, service grants), CMK with rotation, alias, invoices bucket (SSE-KMS + Bucket Key, versioning, public access block, TLS-only and wrong-key deny) |
| `outputs.tf` | Key ARN and alias, bucket name |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars   # put real role ARNs in
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
terraform destroy     # 🧹 schedules key deletion (deletion_window_in_days) and deletes the bucket (lab only)
```

> ⚠️ The roles in `key_admin_role_arns` and `key_user_role_arns` must **exist** before `apply`, or KMS rejects the policy (`MalformedPolicyDocumentException`).
> ⚠️ `terraform destroy` on a key **schedules deletion**. After the window, data encrypted with it is unrecoverable.
