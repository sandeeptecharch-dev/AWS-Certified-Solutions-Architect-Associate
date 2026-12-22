# Terraform: ShopFast Amazon GuardDuty (detector, plans, export, alerts, responder)

**Level:** Intermediate → Advanced · **Cost:** 💰 free for 30 days per account and Region, then per use: $4.40 per million CloudTrail management events, $1.10 per GB of VPC Flow and DNS logs (first 500 GB), plus each protection plan. One KMS key $1/month, S3 and Lambda cents. Prices: ap-south-1, checked 22 Dec 2026.

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0, archive provider 2.8.1); the responder's logic was tested with a fake EC2 client. Not applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | Protection plans, Runtime Monitoring, alert threshold, responder safety switches, retention |
| `main.tf` | Detector, plans, encrypted S3 export, EventBridge → SNS for severity ≥ 7, responder Lambda with a least-privilege role, quarantine security groups |
| `lambda/responder.py` | Tags the instance, swaps it to the quarantine group, snapshots its disks. Never terminates |
| `outputs.tf` | Detector ID, bucket, topic, function, quarantine groups |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
aws guardduty create-sample-findings --detector-id "$(terraform output -raw detector_id)" \
  --finding-types 'CryptoCurrency:EC2/BitcoinTool.B!DNS'      # the alert should arrive within minutes
terraform destroy     # 🧹 deletes the detector AND all its findings
```

> ⚠️ **One detector per account per Region.** If one exists, import it: `terraform import aws_guardduty_detector.this <DETECTOR_ID>`. In an Organization, manage it from the delegated administrator with `aws_guardduty_organization_configuration`.
> ⚠️ **The responder is triple-locked:** `responder_dry_run = true`, only the VPCs you list, only instances tagged `AutoIsolate=true`. Unlock one at a time.
> ⚠️ **`terraform destroy` fails on a non-empty findings bucket** unless `force_destroy_bucket = true` (labs only). In prod you want that failure.
