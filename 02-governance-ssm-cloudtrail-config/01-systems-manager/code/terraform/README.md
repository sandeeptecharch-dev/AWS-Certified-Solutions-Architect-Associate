# Terraform: ShopFast Systems Manager baseline (no SSH, patched every Sunday)

**Level:** Intermediate → Advanced · **Cost:** 💰 free on EC2 (Session Manager, Run Command, Patch Manager, State Manager, Inventory, standard parameters). Small CloudWatch Logs cost for session transcripts. Optional lab t3.micro ~$0.0112/hour outside the free tier.

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | KMS key, Session Manager options, DHMC switch, patch group, maintenance window schedule, optional lab instance |
| `main.tf` | Instance role + profile (least-privilege parameter read), optional DHMC, Session Manager preferences (logged, encrypted, idle timeout), Parameter Store hierarchy, patch baseline + group + maintenance window (25 % at a time), State Manager inventory + agent update, optional lab instance (no key, no inbound, IMDSv2) |
| `outputs.tf` | Instance profile, parameter path, log group, baseline, window, lab instance ID |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
# Put the real secret in AFTER apply, so it never sits in Terraform code or state:
aws ssm put-parameter --name /shopfast/lab/orders-api/PAYMENT_API_KEY --type SecureString \
  --value '<REAL_VALUE>' --overwrite
terraform destroy     # 🧹
```

> ⚠️ `SSM-SessionManagerRunShell` is **one per account per Region**. If someone saved Session Manager preferences in the console, `apply` fails with `DocumentAlreadyExists`: either `terraform import 'aws_ssm_document.session_preferences[0]' SSM-SessionManagerRunShell` or set `manage_session_preferences = false`.
> ⚠️ `enable_default_host_management = true` changes how **every** EC2 instance in the Region is managed. Turn it on deliberately, once, for the whole account.
