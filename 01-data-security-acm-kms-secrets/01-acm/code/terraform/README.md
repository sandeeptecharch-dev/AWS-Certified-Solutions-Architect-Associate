# Terraform: ShopFast TLS certificates (ACM)

**Level:** Intermediate · **Cost:** ACM public certificates are **free**. CloudWatch alarm ~$0.10/month. Needs a Route 53 public hosted zone for a domain you own (💰 $0.50/month per zone).

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags, extra `aws.us_east_1` provider for CloudFront |
| `variables.tf` | Hosted zone, names, key algorithm, optional ALB + target group, TLS policy, alarm threshold |
| `main.tf` | Regional cert + Route 53 validation, optional us-east-1 cert, optional HTTPS:443 + HTTP:80→443 listeners, `DaysToExpiry` alarm, EventBridge expiry rule → encrypted SNS topic |
| `outputs.tf` | Certificate ARNs, validation records, listener ARN, alert topic |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan        # check: validation CNAMEs, ssl_policy TLS13-1-2-2021-06
terraform apply       # waits until ACM says ISSUED (usually < 5 minutes)
terraform destroy     # 🧹 detach the cert from listeners first if they were created outside this module
```

Design rules baked in:

- **DNS validation only**, records owned by Terraform so nobody "cleans them up".
- `create_before_destroy` on certificates: changing names never leaves the ALB without a cert.
- The HTTPS listener uses the **validation** resource's ARN, so it is created only after the cert is `ISSUED`.
- Port 80 only **redirects** (301) to 443.
- Expiry alarm uses `treat_missing_data = breaching`: a missing metric is treated as a problem.
