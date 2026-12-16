# Terraform: ShopFast 3-tier VPC

**Level:** Intermediate · **Cost:** free with defaults (`enable_nat_gateway = false`). 💰 NAT adds ~$0.056/hour each in ap-south-1.

| File | Purpose |
|---|---|
| `versions.tf` | Terraform/provider versions, S3 remote state, default tags |
| `variables.tf` | Inputs with validation |
| `main.tf` | VPC, 3 subnet tiers, IGW, NAT, route tables, S3 gateway endpoint, locked default SG |
| `outputs.tf` | IDs that later modules (ECS, RDS) consume |
| `backend.hcl.example` | Remote state settings (copy to `backend.hcl`) |
| `terraform.tfvars.example` | Example inputs (copy to `terraform.tfvars`) |

## One-time: create the state bucket

```bash
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
BUCKET=shopfast-tfstate-$ACCOUNT_ID-ap-south-1
aws s3api create-bucket --bucket $BUCKET --region ap-south-1 \
  --create-bucket-configuration LocationConstraint=ap-south-1
aws s3api put-bucket-versioning --bucket $BUCKET --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket $BUCKET \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

## Deploy

```bash
cp backend.hcl.example backend.hcl            # put your bucket name in
cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan -out tfplan
terraform apply tfplan
```

Profiles: **lab** `az_count=2, enable_nat_gateway=false` (free) · **dev** `enable_nat_gateway=true, single_nat_gateway=true` · **prod** `az_count=3, enable_nat_gateway=true, single_nat_gateway=false`.

## 🧹 Cleanup

```bash
terraform destroy   # removes NAT + EIP first, so billing stops
```
