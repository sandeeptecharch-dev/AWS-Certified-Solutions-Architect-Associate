# Terraform: ShopFast Firewall Manager policies

**Level:** Advanced · **Prerequisites:** AWS Organizations (all features), a Firewall Manager admin account, AWS Config recording in member accounts, RAM sharing with the organization. Run [`../cli/fms-prereq-check.sh`](../cli/fms-prereq-check.sh) first · **Outcome:** one security group rule and one egress rule set enforced in every account you choose.

> 💰 **Each policy costs $100 per month per Region.** The Network Firewall policy also creates firewalls: **~$288/month per endpoint**. 10 VPCs × 2 AZs = 20 endpoints = **~$5,767/month**. It is **off by default**.

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | OU scope, on/off switch per policy, `remediate` switch, forbidden ports, firewall subnet ranges |
| `main.tf` | Example "forbidden" security group + audit policy; shared rule group + distributed Network Firewall policy |
| `outputs.tf` | Policy IDs and the monthly policy fee |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan          # check policy_cost_usd_per_month and the scope
terraform apply         # remediate = false: reports only
aws fms list-compliance-status --policy-id "$(terraform output -raw sg_audit_policy_id)"
terraform destroy       # 🧹 the Network Firewall policy also removes the firewalls it created
```

> ⚠️ **`remediate = true` changes resources in other teams' accounts.** Run in report mode for 2 to 4 weeks, fix or exclude what you find, then switch it on for one OU at a time.
> ⚠️ **Check the first report by hand.** A `DENY` audit compares port and address *ranges*, so look for matches you did not expect before you allow it to delete rules.
> ⚠️ **Firewall Manager does not write your routes.** Until the VPC owner routes traffic through the new endpoints, you pay for firewalls that inspect nothing.
> ⚠️ **Empty the scope before you destroy:** an endpoint that a route table still points to cannot be removed.
