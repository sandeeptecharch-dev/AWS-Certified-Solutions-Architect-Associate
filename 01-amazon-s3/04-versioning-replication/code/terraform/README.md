# Terraform: versioning + Cross-Region Replication (Mumbai → Singapore) + Object Lock vault

**Level:** Advanced · **Cost:** 💰 $0.086/GB transferred Mumbai → Singapore, replica storage ($0.0138/GB-month Standard-IA in Singapore), PUT requests; RTC +$0.015/GB. Empty buckets and the role: $0.

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Two providers: default (`ap-south-1`) and `aws.dr` (`ap-southeast-1`), S3 remote state, default tags |
| `main.tf` | Source + replica buckets (versioned, private, noncurrent cleanup), least-privilege replication role, replication rule (Standard-IA, delete markers, optional RTC + metrics), optional Object Lock backup vault |
| `variables.tf` | DR Region, replica class, RTC switch, noncurrent days, Object Lock mode/days |
| `outputs.tf` | Bucket names, role ARN, reminder about Batch Replication |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
terraform destroy   # 🧹 lab only
```

> ⚠️ **Object Lock COMPLIANCE can't be undone.** Locked versions can't be deleted by anyone (root included) until retention ends, so `terraform destroy` fails on that bucket. Labs: GOVERNANCE, 1 day.
> ⚠️ For SSE-KMS sources, add `source_selection_criteria { sse_kms_encrypted_objects { status = "Enabled" } }`, a `replica_kms_key_id` in the destination, and KMS permissions for the role.
