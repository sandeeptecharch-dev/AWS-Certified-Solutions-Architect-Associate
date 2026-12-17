# 2.3 Subnets: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [notes.md](notes.md) read; AWS CLI v2 signed in with `aws configure sso`; Terraform ≥ 1.10 for Lab 3 |
| **Estimated cost** | **Free.** Subnets cost nothing. Lab 2 launches no servers. |
| **Region** | `ap-south-1` (Mumbai) |

**🎓 Outcomes:** size subnets on paper, build them with the CLI, and fix the "out of IPs" incident.

> ⚠️ **Cost warning.** Subnets are free, but anything you launch into them is not. Run every 🧹 Cleanup the same day.

---

## 🟢 Lab 1 (Easy): Size ShopFast's subnets on paper

**Goal:** practise the 2^(32−prefix) − 5 rule without touching AWS.

### Steps

1. For each subnet below, write the total and usable IPs:
   `10.0.0.0/24`, `10.0.16.0/20`, `10.0.64.0/26`, `10.0.100.0/28`.
2. ShopFast needs **1,500 checkout tasks per AZ** at peak (one IP each). Which is the smallest prefix that fits?
3. Run the helper to check your answers:
   ```bash
   python3 ../01-vpc-cidr/code/cli/cidr_calc.py 10.0.16.0/20
   ```

### ✅ Expected result

Your table matches the helper. You picked a prefix with at least 1,500 usable IPs.

### 🧹 Cleanup

Nothing to clean. 🙂

---

## 🟡 Lab 2 (Medium): Build 2-AZ, 3-tier subnets with the CLI

**Goal:** create 6 subnets in the right AZs and prove AWS blocks overlaps.

### Steps

1. Run the script (it creates a VPC `10.0.0.0/16` and 6 subnets, tagged `Project=shopfast-lab23`):
   ```bash
   cd code/cli && ./create-subnets.sh
   ```
2. List them in a table:
   ```bash
   aws ec2 describe-subnets --filters Name=tag:Project,Values=shopfast-lab23 \
     --query 'Subnets[].[Tags[?Key==`Name`]|[0].Value,AvailabilityZone,CidrBlock,AvailableIpAddressCount]' --output table
   ```
3. Try to create `10.0.20.0/24` in the same VPC. Read the error.
4. Run the IP usage helper:
   ```bash
   python3 subnet_ip_usage.py --tag-project shopfast-lab23
   ```

### ✅ Expected result

- 6 subnets: public `/24` (251 free), app `/20` (4,091 free), data `/24` (251 free), half in each AZ.
- Step 3 fails with `InvalidSubnet.Conflict`.
- The helper prints every subnet at 0% used.

### 🧹 Cleanup

```bash
./cleanup.sh   # deletes subnets, then the VPC (by tag Project=shopfast-lab23)
```

---

## 🔴 Lab 3 (Real-world): Fix the Diwali "out of IPs" incident with Terraform

**Goal:** ShopFast's app subnets are `/24`. Grow capacity **without downtime**.

### Steps

1. `cd code/terraform`, copy `terraform.tfvars.example` to `terraform.tfvars`.
2. Set the app tier to the "broken" size: `app = { cidrs = ["10.0.16.0/24", "10.0.17.0/24"] }`. Run `terraform plan`.
3. You can't resize a subnet. So **add** a new app subnet pair instead. Create a new tier `app2` with `["10.0.32.0/20", "10.0.48.0/20"]`.
4. `terraform plan` again. Read what will be added and what will be destroyed.
5. Write down how ECS would start using the new subnets (hint: the service's subnet list).

### ✅ Expected result

- The plan **adds** 2 subnets and **destroys** nothing.
- You can explain the safe order: add new subnets → add them to the ECS service → drain the old ones later.

### 🧹 Cleanup

If you ran `apply`: `terraform destroy`. If you only ran `plan`, nothing to clean.
