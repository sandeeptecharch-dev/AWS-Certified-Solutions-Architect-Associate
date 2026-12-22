# Terraform: ShopFast website (private S3 + CloudFront + OAC)

**Level:** Intermediate → Advanced · **Cost:** CloudFront free tier 1 TB + 10M requests/month; S3 storage for a small site: cents. 💰 Beyond the free tier, CloudFront data out to India ≈ $0.109/GB.

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `main.tf` | Private versioned site bucket, OAC, distribution (REST origin, HTTP→HTTPS, Managed-CachingOptimized, Managed-SecurityHeadersPolicy, SPA 403/404 → index.html, optional custom domain/WAF/logs), bucket policy that trusts only this distribution |
| `variables.tf` | Aliases + us-east-1 ACM certificate, price class, optional WAF and logs |
| `outputs.tf` | Bucket, distribution ID, URL, Route 53 alias target |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform apply                                   # ~5 minutes for CloudFront
SITE_BUCKET=$(terraform output -raw site_bucket) DIST_ID=$(terraform output -raw distribution_id) ../cli/deploy-site.sh ../cli/site
terraform destroy                                 # 🧹 ~15 minutes (CloudFront disables first)
```

> ⚠️ Deploy content with your pipeline (assets first, `index.html` last), not with Terraform `aws_s3_object` resources: Terraform is for infrastructure, CI is for releases.
