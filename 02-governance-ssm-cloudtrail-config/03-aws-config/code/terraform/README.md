# Terraform: ShopFast AWS Config (recorder, 10 rules, auto-remediation, alerts)

**Level:** Intermediate → Advanced · **Cost:** 💰 $0.003 per configuration item (continuous) or $0.012 per daily item, $0.001 per rule evaluation (first 100,000/month), SSM Automation $0.002 per step for remediation, S3 cents. A lab recording 6 types costs **cents per day**; recording everything in a busy prod account can be **hundreds of dollars a month** (see notes.md §7).

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | Service-linked role switch, what to record (all vs list, daily overrides, global types), required tags, auto-remediation, alert email |
| `main.tf` | Config bucket (versioned, TLS-only, Glacier IR, 7-year expiry), recorder + delivery channel + status, 10 managed rules, `restricted-ssh` auto-remediation with `AWS-DisableIncomingSSHOnPort22`, EventBridge NON_COMPLIANT → SNS |
| `outputs.tf` | Bucket, recorder, rule names, remediation role, topic |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
aws configservice describe-compliance-by-config-rule \
  --query 'ComplianceByConfigRules[].[ConfigRuleName,Compliance.ComplianceType]' --output table
terraform destroy     # 🧹 stops recording, deletes rules and (lab only) the bucket
```

> ⚠️ **One customer-managed recorder per account per Region.** If Control Tower, Security Hub setup or a colleague already created one, `apply` fails (`MaxNumberOfConfigurationRecordersExceededException`). Import it (`terraform import aws_config_configuration_recorder.this default`) or manage only the rules.
> ⚠️ **Global resources (IAM) in one Region only.** Recording them in every Region multiplies cost for zero benefit.
> ⚠️ Auto-remediation **changes production resources**. Start with `auto_remediate_ssh = false` (manual "Remediate" button), watch for a week, then switch on.
