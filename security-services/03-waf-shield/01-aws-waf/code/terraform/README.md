# Terraform: ShopFast web ACL (AWS WAF)

**Level:** Intermediate → Advanced · **Cost:** 💰 until 31 Jan 2027 about **$13/month** ($5 web ACL + 8 rules × $1) + $0.60 per million requests; from 1 Feb 2027 **$7.30/month per protected resource** + $0.60 per million requests. Logs: CloudWatch vended log price. Alarm $0.10/month. Anti-DDoS and Bot Control are off by default (see `variables.tf` for their price).

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | Scope, Count/Block switch, rate limits, upload path, optional Anti-DDoS and Bot Control |
| `main.tf` | IP block list, web ACL (rate limits, 4 managed groups, label rule for big bodies), association, filtered + redacted logs, alarm → SNS |
| `outputs.tf` | Web ACL ARN, WCU used, log group, topic |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
terraform output web_acl_capacity     # about 1,150 WCU with the defaults
terraform destroy                     # 🧹
```

> ⚠️ `enforce = false` puts the managed groups in **Count**. The two rate limits and the block list are **always active**: check the limits against your real traffic first.
> ⚠️ Attach CloudFront with `web_acl_id = <web_acl_arn output>` on the distribution. `aws_wafv2_web_acl_association` does not work for CloudFront.
