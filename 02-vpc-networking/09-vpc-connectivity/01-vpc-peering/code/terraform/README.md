# Terraform: VPC peering chain (prod ↔ shared ↔ payments)

**Level:** Intermediate · **Cost:** **free** (VPCs, peerings, unattached ENIs). Reachability Analyzer runs: $0.10 each.

> Checked offline with `terraform validate` (Terraform 1.17, AWS provider 6.x). Not yet applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | `vpcs` (CIDR plan from 2.1), `peerings` (requester/accepter pairs), `create_test_enis` |
| `main.tf` | VPCs, app subnets, route tables, peerings with DNS resolution, routes on **both** sides, test SG + ENIs |
| `outputs.tf` | IDs and ready Reachability Analyzer commands |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform apply
terraform output -raw reachability_commands   # run them, expect payments->prod = False
terraform destroy                              # 🧹 delete Reachability paths first (see labs.md)
```
