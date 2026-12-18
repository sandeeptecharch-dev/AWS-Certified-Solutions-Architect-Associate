# Terraform: ShopFast security group chain

**Level:** Intermediate · **Cost:** **free** (VPC and security groups cost nothing).

> Checked offline with `terraform validate` (Terraform 1.17, AWS provider 6.x). Not yet applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags on every resource |
| `variables.tf` | `vpc_id` (or create a lab VPC), ports, `alb_ingress_from_cloudfront_only`, `app_internet_https` |
| `main.tf` | 5 SGs (alb, app, db, cache, endpoints), one resource per rule, SG referencing, locked default SG |
| `outputs.tf` | SG IDs per role and a readable rule summary |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan                 # review: db, cache, endpoints must show NO egress rules
terraform apply
terraform output rule_summary
terraform destroy              # 🧹 free resources, but clean up anyway
```

Design rules baked in:

- Inside the VPC every source is a **security group**, never a CIDR.
- `db`, `cache` and `endpoints` have **no outbound rules**. Replies still work (stateful).
- The VPC's **default SG has no rules** (`aws_default_security_group` with empty body).
- `create_before_destroy` lets you rename an SG without detaching it from running ENIs first.
