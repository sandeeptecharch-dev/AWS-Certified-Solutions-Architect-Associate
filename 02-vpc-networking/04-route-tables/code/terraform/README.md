# Terraform: ShopFast route tables

**Level:** Intermediate · **Cost:** free with defaults. 💰 `enable_nat_gateway = true` adds one NAT gateway per AZ (~$0.056/hour each in ap-south-1, plus per GB).

| File | Purpose |
|---|---|
| `versions.tf` | Terraform/provider versions, S3 remote state, default tags |
| `variables.tf` | AZs, CIDRs per tier, optional payments subnets, NAT switch |
| `main.tf` | VPC, IGW, subnets, main table locked to local-only, public / per-AZ app / data tables, optional NAT, free S3 endpoint |
| `outputs.tf` | Route table and subnet IDs |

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
terraform destroy
```
