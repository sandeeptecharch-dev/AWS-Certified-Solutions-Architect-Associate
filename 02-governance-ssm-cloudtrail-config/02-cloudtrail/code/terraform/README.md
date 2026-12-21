# Terraform: ShopFast audit trail (CloudTrail → S3 + CloudWatch Logs + alarms)

**Level:** Intermediate → Advanced · **Cost:** 💰 first copy of management events **free**; KMS key $1/month; S3 storage cents/month; CloudWatch Logs ingestion $0.67/GB (Mumbai); 6 alarms × $0.10/month. Data events ($0.10/100k) and Insights ($0.35/100k) only if you turn them on.

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | Trail name, org trail switch, KMS, retention, Object Lock, data-event buckets, Insights, alert email |
| `main.tf` | KMS key (CloudTrail encrypts only for this trail), log bucket (versioned, TLS-only, Glacier IR after 90 days, optional Object Lock, no-delete policy outside labs), CloudWatch Logs copy + role, multi-Region trail with log file validation and advanced event selectors, 6 CIS-style metric filters + alarms, EventBridge rule for trail tampering → SNS |
| `outputs.tf` | Trail ARN, bucket, log group, key, topic, alarm names |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
aws cloudtrail get-trail-status --name shopfast-audit --query IsLogging   # true
terraform destroy     # 🧹 lab only (environment = "lab" sets force_destroy on the bucket)
```

> ⚠️ **Already have a trail?** (AWS Control Tower, an org trail, an old console trail.) The *first* copy of management events per Region is free; **this trail becomes a second copy at $2.00 per 100,000 events.** Check with `aws cloudtrail describe-trails --include-shadow-trails` first.
> ⚠️ Only **5 trails per Region** per account. An organization trail counts in every member account.
