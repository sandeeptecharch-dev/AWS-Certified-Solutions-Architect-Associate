# 2.4 Route tables: Cheat sheet

| | |
|---|---|
| **Level** | Beginner → Advanced (revision) |
| **Prerequisites** | [notes.md](notes.md) |
| **Estimated cost** | Free to read 🙂 |

**🎓 Outcome:** revise route tables in 3 minutes before an interview or exam.

---

## 🧠 One-line analogy

Route table = **road signs** at the exit of each building. Route = "destination → which gate". Main route table = the default sign for buildings that forgot their own.

## 🔑 Must-remember rules

- **Route = destination CIDR → target.**
- **`local` route** (VPC CIDR) is in every table and can't be deleted.
- **One subnet → exactly one route table.** One table → many subnets.
- **No explicit association → main route table.** Keep main = `local` only.
- **Longest prefix match:** the most specific route wins (`/24` beats `/16` beats `/0`).
- **Route tables don't filter ports.** Security groups and NACLs do.

## 🗂️ ShopFast route tables

| Table | Routes | Subnet type |
|---|---|---|
| rt-public | local, `0.0.0.0/0 → igw` | Public |
| rt-app-a/b/c | local, `0.0.0.0/0 → nat` (same AZ), `pl-s3 → vpce` | Private |
| rt-data | local, `pl-s3 → vpce` | Isolated |
| main | local | Nobody should use it |

## 🎯 Target prefixes

`igw-` Internet Gateway · `eigw-` egress-only IGW (IPv6) · `nat-` NAT gateway · `vpce-` endpoint · `pcx-` peering · `tgw-` Transit Gateway · `vgw-` VPN gateway · `eni-` network interface (appliance)

## 💻 CLI

```bash
aws ec2 create-route-table --vpc-id <VPC_ID>
aws ec2 create-route --route-table-id <RT_ID> --destination-cidr-block 0.0.0.0/0 --gateway-id <IGW_ID>
aws ec2 create-route --route-table-id <RT_ID> --destination-cidr-block 0.0.0.0/0 --nat-gateway-id <NAT_ID>
aws ec2 associate-route-table --route-table-id <RT_ID> --subnet-id <SUBNET_ID>
aws ec2 replace-route-table-association --association-id <ASSOC_ID> --route-table-id <RT_ID>
aws ec2 describe-route-tables --filters Name=vpc-id,Values=<VPC_ID> --output table
aws ec2 delete-route --route-table-id <RT_ID> --destination-cidr-block 0.0.0.0/0
```

## 📏 Limits (default)

- 200 route tables per VPC (adjustable).
- 50 non-propagated routes per route table (adjustable up to 1,000).

## 💰 Pricing

- Route tables: free. Targets cost: NAT ~$0.056/hour + ~$0.056/GB (ap-south-1). Gateway endpoints for S3/DynamoDB: free.

## ✅ Best practices

- Associate every subnet explicitly (Terraform does it for you).
- One app route table per AZ → own-AZ NAT.
- Alert on route changes (CloudTrail → EventBridge → SNS).
- Check paths with VPC Reachability Analyzer before a launch.
