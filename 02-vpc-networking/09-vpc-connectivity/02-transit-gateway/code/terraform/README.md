# Terraform: Transit Gateway hub with prod / non-prod / shared segments

**Level:** Intermediate → Advanced · **Cost:** 💰 3 VPC attachments × $0.07/hour ≈ **$0.21/hour** (~$153/month) + $0.02/GB. Run `terraform destroy` the same day.

> Checked offline with `terraform validate` (Terraform 1.17, AWS provider 6.x). Not yet applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state, default tags |
| `variables.tf` | `vpcs` with a `segment`, `propagations`, `blackholes`, `az_count`, alarm topic |
| `main.tf` | VPCs with app `/20` + TGW `/28` subnets per AZ, TGW with defaults **off**, 3 route tables, associations, propagations, blackhole, VPC routes, test ENIs, drop alarms |
| `outputs.tf` | IDs, cost estimate, route-listing commands |

## Expected result

| From → To | Path found? | Why |
|---|---|---|
| prod → shared | ✅ | `rt-prod` learns shared |
| dev → shared | ✅ | `rt-nonprod` learns shared |
| dev → prod | ❌ | `rt-nonprod` has `10.0.0.0/16` = **blackhole** |
| shared → dev | ✅ | `rt-shared` learns everything |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform apply                           # TGW takes a few minutes
terraform output -raw show_routes_command # read each segment's routes
terraform destroy                         # 🧹 stops the $0.21/hour
```
