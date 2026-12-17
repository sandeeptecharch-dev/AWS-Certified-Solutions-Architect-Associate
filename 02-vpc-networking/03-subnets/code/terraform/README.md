# Terraform: ShopFast subnets

**Level:** Intermediate · **Cost:** free (VPC + subnets only, no gateways).

| File | Purpose |
|---|---|
| `versions.tf` | Terraform/provider versions, S3 remote state, default tags |
| `variables.tf` | AZs and tier CIDRs (validated: one CIDR per AZ) |
| `main.tf` | VPC, one subnet per tier per AZ, locked default SG |
| `outputs.tf` | Subnet IDs grouped by tier |

## Deploy

```bash
cp backend.hcl.example backend.hcl          # put your state bucket name in (see 2.2 README)
cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan -out tfplan                  # lab profile: 1 VPC + 6 subnets + default SG
terraform apply tfplan
```

## 🧹 Cleanup

```bash
terraform destroy
```
