# 2.6 NAT Gateway: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [notes.md](notes.md) read; AWS CLI v2 signed in with `aws configure sso`; permission to create IAM roles (for SSM); Terraform ≥ 1.10 for Lab 3 |
| **Estimated cost** | Lab 1: **free**. Lab 2: 💰 ~$0.10 for one hour. Lab 3: 💰 ~$0.20–0.30 for one hour. |
| **Region** | `ap-south-1` (Mumbai) |

**🎓 Outcomes:** trace a packet through a NAT, build the classic NAT lab, and design NAT for high availability.

> ⚠️ **Cost warning: NAT gateways are NOT free.** Each one bills ~$0.056/hour (≈ $41/month) **plus** ~$0.056 per GB, from the minute it is created. Its **Elastic IP keeps billing ($0.005/hour) after the NAT is deleted** until you release it. Run every 🧹 Cleanup the same day. Set an [AWS Budget](https://console.aws.amazon.com/billing/home#/budgets) alert at $5 before you start.
>
> The scripts were checked offline only (shell syntax, `terraform validate` and `terraform plan` with no account). They have not been run against a live AWS account yet.

---

## 🟢 Lab 1 (Easy): Trace the packet and pick the design (paper exercise)

**Goal:** read route tables like a senior engineer.

ShopFast staging VPC `10.1.0.0/16`, two AZs:

| Route table | Subnets | Routes |
|---|---|---|
| `rt-public` | `public-a 10.1.0.0/24`, `public-b 10.1.1.0/24` | `10.1.0.0/16 → local`, `0.0.0.0/0 → igw-0aa` |
| `rt-app` | `app-a 10.1.16.0/20`, `app-b 10.1.32.0/20` | `10.1.0.0/16 → local`, `0.0.0.0/0 → nat-0a (in public-a)` |

Answer:

1. Order worker `10.1.33.9` in `app-b` calls the courier API. List every hop, and say which source IP the courier sees.
2. AZ-a has an outage. What happens to order workers in AZ-b? Why?
3. Name two charges this design adds for AZ-b traffic, compared to a NAT in AZ-b.
4. Someone moves `nat-0a` into `app-a` "to keep it private." What breaks?
5. 70% of NAT traffic is to S3. What free change cuts the bill?
6. Redesign it for production in one sentence, then give a second option using the newer NAT type.

### ✅ Expected result

Six short answers. Check them in [solutions.md](solutions.md).

### 🧹 Cleanup

Nothing to clean. 🙂

---

## 🟡 Lab 2 (Medium): The classic lab: NAT + Elastic IP + route, then ping from instance B 💰

**Goal:** private instance B can't reach the internet. Add a NAT gateway and watch it work. You will see that the internet sees **the NAT's Elastic IP**, not B.

This builds on the Demo VPC from earlier lessons: Demo VPC, `demo-public` and `demo-private` subnets, instances A and B, route table `demo-private`.

### Steps

1. Build the Demo VPC, both subnets, both route tables and instances A and B (no NAT yet). Tagged `Project=shopfast-lab26`:
   ```bash
   cd code/cli && ./create-demo-vpc.sh
   ```
2. Try to reach B **before** the NAT:
   ```bash
   ./test-from-b.sh
   ```
   Wait for it to finish (up to 10 minutes).
3. Look at the `demo-private` route table in the VPC console. Write down its routes.
4. Add the NAT (Elastic IP → NAT in **demo-public** → `0.0.0.0/0 → nat` in **demo-private**):
   ```bash
   ./add-nat.sh
   ```
   🖱️ *Console way:* **VPC console → NAT gateways → Create** → name `demo-nat`, subnet `demo-public`, **Allocate Elastic IP** → wait until *Available* → **Route tables → demo-private → Edit routes → `0.0.0.0/0` → NAT gateway**.
5. Test again:
   ```bash
   ./test-from-b.sh
   ```
6. Bonus: open **Systems Manager → Session Manager → Start session → demo-ec2-b** and run `ping -c 3 google.com` and `curl -s https://checkip.amazonaws.com` yourself.
7. Bonus question: can you now open a connection **from your laptop to B**? Why or why not?

### ✅ Expected result

- Step 2: `❌ B is not online in SSM`. B has no route to the internet, so even its SSM agent can't call home.
- Step 3: only `10.0.0.0/16 → local`.
- Step 4: route table shows `0.0.0.0/0 → nat-…  active`.
- Step 5: `3 packets transmitted, 3 received` and *Outbound IP seen by the internet* = the NAT's Elastic IP.
- Step 7: no. NAT is outbound-only. B still has no public IP and nothing inbound is allowed.

### 🧹 Cleanup (do it now)

```bash
./cleanup.sh
# 1. deletes the NAT gateway and WAITS until it is "deleted"
# 2. RELEASES the Elastic IP (deleting the NAT does not release it; an idle EIP is billed)
# 3. terminates instances A and B
# 4. deletes the IAM role, IGW, subnets, route tables, SG and the VPC
```

If the VPC delete says *"has dependencies"*, the NAT's network interface is still being removed. The script retries for 3 minutes. If it still fails, wait a few minutes and run `./cleanup.sh` again.

Check that nothing is left:
```bash
aws ec2 describe-nat-gateways --filter Name=tag:Project,Values=shopfast-lab26 --query 'NatGateways[].State'
# Expected: [] or ["deleted"]
aws ec2 describe-addresses --filters Name=tag:Project,Values=shopfast-lab26
# Expected: { "Addresses": [] }
```

---

## 🔴 Lab 3 (Real-world): The single-NAT checkout outage, fixed with Terraform 💰

**Goal:** reproduce the end-of-season sale incident in 2 AZs, then fix it with per-AZ NATs, then try a regional NAT.

### Steps

1. `cd code/terraform`, copy `backend.hcl.example` to `backend.hcl` and `terraform.tfvars.example` to `terraform.tfvars`. It starts with `nat_mode = "single"`, 2 AZs and one test instance per AZ.
2. Deploy:
   ```bash
   terraform init -backend-config=backend.hcl
   terraform apply
   terraform output app_route_targets
   ```
3. Audit the design:
   ```bash
   python3 ../cli/nat_audit.py --vpc-id $(terraform output -raw vpc_id)
   ```
4. Simulate an AZ-a NAT failure by deleting it outside Terraform:
   ```bash
   aws ec2 delete-nat-gateway --nat-gateway-id $(terraform output -json nat_gateway_ids | jq -r .a)
   ```
   Wait 2 minutes. Look at both app route tables in the console. Then run this on **both** test instances (Session Manager or Run Command): `curl -m 5 -s https://checkip.amazonaws.com || echo FAILED`.
5. Fix it: set `nat_mode = "per_az"` in `terraform.tfvars`, then `terraform apply`. Run the audit and the curl test again.
6. Break AZ-a again (repeat step 4 with the new `a` NAT). Test both instances.
7. Try the new design: `nat_mode = "regional"`, `terraform apply`. Compare `terraform output nat_public_ips` with step 5, and check which subnets the plan removed.
8. Estimate the monthly bill for ShopFast (3 AZs, 20 TB/month, 70% to S3/DynamoDB):
   ```bash
   python3 ../cli/nat_cost.py --azs 3 --gb 20000 --aws-share 0.7
   ```

### ✅ Expected result

- Step 3: `❌ nat-… serves 2 AZs` and `❌ cross-AZ` for the `app-b` subnet.
- Step 4: both routes show **blackhole**; **both** instances print `FAILED`. One AZ's NAT took out two AZs.
- Step 5: two NATs, two EIPs; each app table points to its own AZ's NAT. The audit has no ❌.
- Step 6: only the AZ-a instance fails. AZ-b keeps working. That's the HA design.
- Step 7: no `nat_public` subnets, no EIPs in the outputs, one NAT ID used by both route tables.
- Step 8: per-AZ NAT + gateway endpoints is about $470/month vs about $1,254 without endpoints.

### 🧹 Cleanup

```bash
terraform destroy
# Deletes every NAT, releases every EIP Terraform created, terminates test instances, removes the VPC.
aws ec2 describe-addresses --filters Name=tag:Project,Values=shopfast-lab26
# Expected: { "Addresses": [] }
```

If you deleted a NAT by hand in steps 4 or 6, its EIP is still managed by Terraform, so `destroy` releases it too. If `destroy` fails on the VPC, wait a few minutes for NAT network interfaces to disappear and run it again.
