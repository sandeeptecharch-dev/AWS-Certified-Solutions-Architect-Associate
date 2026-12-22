# Terraform: DDoS-resilient edge (origin lock + optional Shield Advanced)

**Level:** Advanced · **Cost:** 💰 Part A (origin lock + 4 alarms): **$0.40/month**. Part B (Shield Advanced protections) creates nothing unless you list resources, and works only with an **existing** subscription (**$3,000/month, 1-year commitment**, plus data transfer fees).

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.
> 🛑 This code **never** creates the Shield Advanced subscription. That is a purchase: do it by hand, with finance approval.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | ALB, listener, target group, origin secret, alarms, optional Shield Advanced resources and contacts |
| `main.tf` | **A:** CloudFront prefix list on the SG, secret-header listener rule, ALB alarms. **B:** protections, protection group, alarm-based health check, proactive engagement, `DDoSDetected` alarms |
| `outputs.tf` | Header name, topic, protection IDs |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
export TF_VAR_origin_verify_values="[\"$(openssl rand -hex 24)\"]"
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
terraform destroy     # 🧹 also removes Shield protections, but NOT the subscription
```

> ⚠️ **Order matters:** 1) add the header to the CloudFront origin and wait until it is deployed, 2) apply this code, 3) set the listener's default action to a fixed **403**, 4) remove the old `0.0.0.0/0` rule from the security group. Any other order can take the shop down.
> ⚠️ The secret ends up in the Terraform state. Keep the state bucket private and encrypted.
