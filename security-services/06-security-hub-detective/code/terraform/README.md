# Terraform: ShopFast findings hub (Security Hub CSPM + Detective)

**Level:** Intermediate → Advanced · **Cost:** 💰 Security Hub CSPM is free for 30 days, then $0.001 per security check (first 100,000 a month) plus AWS Config recording. Detective (off by default) is free for 30 days, then $2.50 per GB in Mumbai. Security Hub Essentials (off by default) is free for 30 days, then about $4.16 per EC2 instance per month.

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | Standards, Regions to aggregate, critical apps, and the two paid switches |
| `main.tf` | Security Hub CSPM, standards, aggregator, 2 automation rules, insight, custom action, EventBridge → SNS alerts, optional Detective graph, optional Essentials plan |
| `outputs.tf` | Hub, standards, insight, topic and graph ARNs |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
terraform destroy     # 🧹 turns Security Hub CSPM off and deletes the Detective graph if it was created
```

> ⚠️ **AWS Config must be recording first** ([11.2.3](../../../02-governance-ssm-cloudtrail-config/03-aws-config/notes.md)). Without it, controls have nothing to check and Config.1 fails.
> ⚠️ **Is Security Hub already on in this account?** Then import it instead of creating it: `terraform import aws_securityhub_account.this <YOUR_ACCOUNT_ID>`. A later `destroy` would turn it off for everyone.
> ⚠️ **Deleting a Detective graph cannot be undone.** Up to a year of history goes with it.
> ⚠️ **`enable_essentials = true` starts the paid plan.** This provider version has no argument for the free core plan. Use the CLI for that: `aws securityhub enable-security-hub-v2 --security-hub-plan SECURITYHUB`.
> In an AWS Organization, run this in the **delegated administrator** (security) account.
