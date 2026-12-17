# 2.4 Route tables: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [notes.md](notes.md) read; AWS CLI v2 signed in with `aws configure sso`; Terraform ≥ 1.10 for Lab 3 |
| **Estimated cost** | **Free.** No NAT gateway and no servers are created. |
| **Region** | `ap-south-1` (Mumbai) |

**🎓 Outcomes:** read route tables like a router, build public/private/isolated tables, and reproduce the "forgotten association" incident.

> ⚠️ **Cost warning.** Route tables, IGWs and gateway endpoints are free. If you add a NAT gateway yourself, it is 💰 billed hourly. Run every 🧹 Cleanup the same day.

---

## 🟢 Lab 1 (Easy): Be the router (paper exercise)

**Goal:** practise longest prefix match.

ShopFast's `rt-app-a` has these routes:

| Destination | Target |
|---|---|
| `10.0.0.0/16` | local |
| `0.0.0.0/0` | nat-a |
| `172.20.0.0/16` | vgw-hq (VPN to head office) |
| `pl-s3` (S3 prefix list) | vpce-s3 |

### Steps

For each packet, write the target:

1. `10.0.64.10` (Aurora writer)
2. `142.250.183.4` (a public website)
3. `172.20.8.15` (warehouse system at head office)
4. An S3 address inside `pl-s3`
5. `10.1.4.4` (the staging VPC, not peered)

### ✅ Expected result

You can name the winning route and the reason for each. Check in [solutions.md](solutions.md).

### 🧹 Cleanup

Nothing to clean. 🙂

---

## 🟡 Lab 2 (Medium): Build public, private and isolated route tables with the CLI

**Goal:** see that only routes make a subnet public.

### Steps

1. Run the script. It builds a VPC, an IGW, 3 subnets and 3 route tables (tagged `Project=shopfast-lab24`):
   ```bash
   cd code/cli && ./create-route-tables.sh
   ```
2. Audit the VPC:
   ```bash
   python3 route_audit.py --tag-project shopfast-lab24
   ```
3. Open **VPC console → Your VPCs → the lab VPC → Resource map**. Follow each subnet to its route table.

### ✅ Expected result

| Subnet | Route table | Type |
|---|---|---|
| `public-a` 10.0.0.0/24 | rt-public | public |
| `app-a` 10.0.16.0/20 | rt-app-a | isolated (no NAT in the free lab) |
| `data-a` 10.0.64.0/24 | rt-data | isolated |

### 🧹 Cleanup

```bash
./cleanup.sh   # removes associations, route tables, subnets, IGW, VPC (tag Project=shopfast-lab24)
```

---

## 🔴 Lab 3 (Real-world): Reproduce and fix the "forgotten association" incident

**Goal:** prove that a forgotten subnet falls back to the main route table, then fix it in Terraform.

### Steps

1. `cd code/terraform`, copy `terraform.tfvars.example` to `terraform.tfvars`, then `terraform init` and `terraform apply`.
2. Create a new "payments" subnet **outside** Terraform, with no association:
   ```bash
   VPC_ID=$(terraform output -raw vpc_id)
   aws ec2 create-subnet --vpc-id $VPC_ID --cidr-block 10.0.70.0/24 --availability-zone ap-south-1a \
     --tag-specifications 'ResourceType=subnet,Tags=[{Key=Name,Value=payments-a}]'
   python3 ../cli/route_audit.py --vpc-id $VPC_ID
   ```
3. Read the audit line for `payments-a`.
4. Delete the hand-made subnet. Add `payments` as a proper subnet in Terraform (add `"10.0.70.0/24"` to `payments_cidrs` in `terraform.tfvars`) and `apply` again.
5. Run the audit once more.

### ✅ Expected result

- Step 3: `payments-a` shows **MAIN** and **isolated**. In production that means payment calls time out.
- Step 5: `payments-a` shows an **explicit** association to `rt-app-a`. With `enable_nat_gateway = true` (💰) that table also gets `0.0.0.0/0 → nat-a`.

### 🧹 Cleanup

```bash
terraform destroy
```
