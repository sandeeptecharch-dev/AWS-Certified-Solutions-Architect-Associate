# Terraform: ShopFast Amazon Inspector (scanning, ECR rules, suppression, alerts)

**Level:** Intermediate → Advanced · **Cost:** 💰 per scanned resource: $0.0005 per Lambda function-hour (~$0.36/month each), $0.11 per ECR image pushed + $0.01 per re-scan, $0.0021 per EC2 instance-hour (~$1.51/month each), plus one KMS key $1/month. New accounts get 15 days free. Prices: ap-south-1, checked 22 Dec 2026.

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | What to scan, which image repositories get continuous or on-push scanning, accepted CVEs, alert email |
| `main.tf` | Inspector enabler, ECR enhanced scanning rules, suppression rules, EventBridge → encrypted SNS for critical + exploitable + fixable findings |
| `outputs.tf` | Scan types, topic, rule name |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
aws inspector2 batch-get-account-status --query 'accounts[0].resourceState.{ecr:ecr.status,lambda:lambda.status,ec2:ec2.status}'
terraform destroy     # 🧹 turns Inspector off for these types and removes the alerts
```

> ⚠️ **`manage_ecr_scanning` replaces the registry-wide scanning rules** of the account. Look first: `aws ecr get-registry-scanning-configuration`. Destroying resets the registry to basic scanning with no rules.
> ⚠️ **`terraform destroy` disables Inspector** for the chosen types, also if someone had turned it on before you. Findings are removed after 24 hours.
> ⚠️ In an AWS Organization, the **delegated administrator** decides what is on. Use `aws_inspector2_organization_configuration` there instead of one enabler per account.
