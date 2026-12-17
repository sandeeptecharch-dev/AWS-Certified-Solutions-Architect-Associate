# Terraform: ShopFast NAT gateway (single, per-AZ or regional)

**Level:** Intermediate → Advanced · **Cost:** 💰 **NOT free.** Each zonal NAT ~$0.056/hour + ~$0.056/GB + EIP $0.005/hour (ap-south-1); a regional NAT is billed per active AZ. `create_test_instances = true` adds a t3.micro per AZ (~$0.0112/hour). Run `terraform destroy` the same day.

> Checked offline with `terraform validate` (Terraform 1.17, AWS provider 6.x). Not yet applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Terraform/provider versions, S3 remote state, default tags |
| `variables.tf` | `nat_mode`, AZ list, gateway endpoints, test instances, alarm topic |
| `main.tf` | VPC, IGW, dedicated NAT subnets, EIPs, zonal or regional NAT, per-AZ app route tables, S3/DynamoDB gateway endpoints, `ErrorPortAllocation` alarms, optional SSM test instances |
| `outputs.tf` | NAT IDs, NAT public IPs, which NAT each AZ uses, test instance IDs |

## Modes

| `nat_mode` | NATs | Public subnets | HA across AZs | Use for |
|---|---|---|---|---|
| `single` | 1 (first AZ) | yes | ❌ | dev/staging only |
| `per_az` | 1 per AZ | yes, a /26 per AZ | ✅ | production (default) |
| `regional` | 1 regional | **no** | ✅ (auto-expands, up to ~60 min for a new AZ) | new VPCs, public NAT only |
| `none` | 0 | no | n/a | isolated workloads |

## Deploy

```bash
cp backend.hcl.example backend.hcl          # state bucket: see 2.2 code/terraform/README.md
cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan -out tfplan
terraform apply tfplan
terraform output app_route_targets           # which NAT each AZ uses
```

## 🧹 Cleanup

```bash
terraform destroy   # deletes NATs, RELEASES the EIPs, terminates test instances
aws ec2 describe-addresses --filters Name=tag:Project,Values=shopfast-lab26 --query 'Addresses[].PublicIp'
# Expected: []  (no EIPs left behind)
```
