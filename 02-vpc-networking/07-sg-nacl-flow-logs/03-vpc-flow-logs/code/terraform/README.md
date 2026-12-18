# Terraform: ShopFast VPC Flow Logs (S3 Parquet + CloudWatch REJECT alarm)

**Level:** Advanced · **Cost:** 💰 pay per GB of logs (Mumbai: $0.335/GB to S3 + $0.058/GB Parquet, $0.67/GB to CloudWatch Logs). A quiet lab VPC costs cents per day; the S3 bucket, role, alarm and SNS topic are free or nearly free.

> Checked offline with `terraform validate` (Terraform 1.17, AWS provider 6.x). Not yet applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | `vpc_id` (or lab VPC), `aggregation_interval`, retention and lifecycle days, `alarm_email` |
| `main.tf` | Private encrypted bucket + lifecycle + delivery policy, **ALL → S3 Parquet**, log group + least-privilege role, **REJECT → CloudWatch**, metric filter, alarm, SNS |
| `outputs.tf` | Flow log IDs, S3 path for Athena, log group, record format |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform apply
aws ec2 describe-flow-logs --flow-log-ids $(terraform output -json flow_log_ids | jq -r '.[]') \
  --query 'FlowLogs[].[FlowLogId,DeliverLogsStatus]' --output table      # expect SUCCESS
terraform destroy   # 🧹 the bucket must be empty first: aws s3 rm s3://<bucket> --recursive (and delete old versions)
```

Why two flow logs? **ALL** traffic is big, so it goes to S3 (half the price, cheap storage, Athena). **REJECT** traffic is small and is what you alarm on, so it goes to CloudWatch Logs.
