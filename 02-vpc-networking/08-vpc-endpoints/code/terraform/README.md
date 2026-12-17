# Terraform: ShopFast VPC endpoints (gateway + interface + locked-down S3)

**Level:** Intermediate → Advanced · **Cost:** Gateway endpoints **free**. 💰 Interface endpoints ~$0.013/hour **per endpoint per AZ** + ~$0.01/GB (ap-south-1). Defaults = 4 endpoints × 1 AZ ≈ $0.05/hour, plus a t3.micro test instance (~$0.0112/hour). Run `terraform destroy` the same day.

> Checked offline with `terraform validate` (Terraform 1.17, AWS provider 6.x). Not yet applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Terraform/provider versions, S3 remote state, default tags |
| `variables.tf` | AZs, `endpoint_az_count` (cost knob), `interface_services`, AWS-owned S3 ARNs, test instance, alarms |
| `main.tf` | Private-only VPC (no IGW, no NAT), per-AZ route tables, S3 + DynamoDB gateway endpoints with least-privilege policies, interface endpoints with private DNS, VPC-only "receipts" bucket, a "blocked" bucket, log group, SSM test instance, `PacketsDropped` alarms |
| `outputs.tf` | Endpoint IDs, prefix lists, monthly cost estimate, bucket names, ready-made Lab 3 test command |

## What it proves

| Test from the private instance | Expected | Why |
|---|---|---|
| `getent hosts logs.ap-south-1.amazonaws.com` | `10.0.16.x` | Interface endpoint + private DNS |
| Read `receipts/hello.txt` | ✅ | Gateway endpoint + endpoint policy allows it + bucket policy sees the right `aws:SourceVpce` |
| Read `blocked/hello.txt` | ❌ AccessDenied | IAM allows it, but the **endpoint policy** does not |
| `aws logs create-log-stream` | ✅ | `logs` interface endpoint |
| `curl checkip.amazonaws.com` | ❌ timeout | No IGW, no NAT |
| Read `receipts/hello.txt` **from your laptop** | ❌ AccessDenied | Bucket policy denies requests not coming through the VPC endpoint |

## Deploy

```bash
cp backend.hcl.example backend.hcl          # state bucket: see 2.2 code/terraform/README.md
cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan -out tfplan
terraform apply tfplan
terraform output interface_endpoint_monthly_cost_usd
eval "$(terraform output -raw lab3_test_command)"   # prints a command ID; read it with get-command-invocation
```

## 🧹 Cleanup

```bash
terraform destroy   # deletes endpoints (stops hourly billing), instance, buckets (force_destroy), log group
aws ec2 describe-vpc-endpoints --filters Name=tag:Project,Values=shopfast-lab28 --query 'VpcEndpoints[].State'
# Expected: []  (or only "deleted")
```
