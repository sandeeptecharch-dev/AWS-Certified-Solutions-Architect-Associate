# Terraform: ShopFast image upload events (S3 → SQS, EventBridge) + monitoring

**Level:** Advanced · **Cost:** notifications free; SQS free tier (1M requests/month); 💰 EventBridge $1 per million S3 events; request metrics ~$0.30 per metric per month (off in the example tfvars).

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `main.tf` | Images bucket; resize queue + DLQ (SSE-SQS) with a policy that trusts only this bucket; bucket notification (prefix + suffix) with EventBridge on; EventBridge rule for large uploads → review queue; request metrics filter; alarms on S3 5xx, SQS age and DLQ |
| `variables.tf` | Upload prefix/suffix, large-upload size, metrics switch, alarm topic |
| `outputs.tf` | Queue URLs, a one-line test command |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform apply
terraform output -raw test_command   # run it, see the event in SQS
terraform destroy                    # 🧹 lab only
```

> ⚠️ The resizer (Module 07) must write to `images/products/`, never to `images/uploads/`, or every output triggers a new event (infinite loop).
