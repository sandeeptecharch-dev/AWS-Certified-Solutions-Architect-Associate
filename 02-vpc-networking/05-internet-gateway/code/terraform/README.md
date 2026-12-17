# Terraform: ShopFast Internet Gateway (the 4 keys)

**Level:** Intermediate · **Cost:** free with defaults. 💰 `create_web_server = true` runs a t3.micro (~$0.0112/hour) and a public IPv4 ($0.005/hour).

| File | Purpose |
|---|---|
| `versions.tf` | Terraform/provider versions, S3 remote state, default tags |
| `variables.tf` | Web server switch, public IP / Elastic IP switches, allowed CIDRs |
| `main.tf` | VPC, IGW (key 1), route (key 2), SG (key 4), landing page EC2 with optional public IP or EIP (key 3) |
| `outputs.tf` | IGW ID, instance ID, private and public IP |

## Deploy

```bash
cp backend.hcl.example backend.hcl          # state bucket: see 2.2 code/terraform/README.md
cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan -out tfplan
terraform apply tfplan
```

## 🧹 Cleanup

```bash
terraform destroy   # stops EC2 + public IP billing
```
