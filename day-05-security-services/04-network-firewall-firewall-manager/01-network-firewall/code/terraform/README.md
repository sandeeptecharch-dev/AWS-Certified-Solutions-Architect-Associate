# Terraform: ShopFast central Network Firewall (attached to the Transit Gateway)

**Level:** Advanced · **Prerequisites:** a Transit Gateway, spoke attachments and an egress VPC with NAT gateways ([2.9](../../../../../02-vpc-networking/09-vpc-connectivity/README.md)) · **Outcome:** every VPC-to-VPC and internet-bound connection is inspected in one place.

> 💰 **This is the most expensive code in the course so far.** 3 AZs = **~$865/month** before any traffic, plus **$0.065/GB**, plus the Transit Gateway attachment ($0.07/hour) and data ($0.02/GB). **The meter starts at `apply`, even with `cutover = false`.** To practise, use the [labs](../../../labs.md) instead (one endpoint, about $0.41/hour).

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | Transit Gateway and attachment IDs, AZ IDs, CIDRs, domain allow list, `cutover` switch, protections |
| `main.tf` | 3 rule groups, strict-order policy, firewall, 2 Transit Gateway route tables, logs (ALERT to CloudWatch, FLOW to S3), alarm |
| `rules/*.rules` | Suricata rules, kept in their own files so they are easy to review in a pull request |
| `outputs.tf` | ARNs, attachment and route table IDs, fixed monthly cost |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan                           # read estimated_fixed_cost_usd_per_month first
terraform apply                          # cutover = false: no live traffic is moved, but 💰 billing starts
terraform apply -var cutover=true        # in a change window: spokes + egress move together
terraform apply -var cutover=false       # ⚠️ NOT a rollback: see below
```

> ⚠️ **Rollback.** Setting `cutover` back to `false` removes the associations, it does not restore the old ones. Before cutover, write down each attachment's current route table (`aws ec2 get-transit-gateway-route-table-associations`), so you can re-associate it by hand.
> ⚠️ **Egress VPC:** the route table of its NAT gateway subnets must send your spoke CIDRs back to the Transit Gateway. This stack does not manage that VPC.
> ⚠️ **Destroy:** first `apply` with `protect_from_changes=false`, move the spokes back, empty the flow-log bucket, then `terraform destroy`.
> ℹ️ This code uses a **Classic** policy. Next Generation policies (November 2026) have their own API, and AWS provider 6.75.0 has no resource for them yet.
