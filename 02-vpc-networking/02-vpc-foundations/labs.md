# 2.2 VPC Foundations: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [notes.md](notes.md) read; AWS CLI v2 signed in with `aws configure sso`; Terraform ≥ 1.10 for Lab 3 |
| **Estimated cost** | Labs 1–2: **free**. Lab 3: free without NAT; 💰 ~$0.06–0.20 if you run a NAT gateway for up to an hour |
| **Region** | `ap-south-1` (Mumbai) |

**🎓 Outcomes:** build a VPC three ways, read a route table like a senior engineer, and fix a real HA design flaw.

> ⚠️ **Cost warning.** VPCs, subnets, route tables and Internet Gateways are free. **NAT gateways and Elastic IPs are billed by the hour** even when idle. Run every 🧹 Cleanup the same day.

---

## 🟢 Lab 1 (Easy): Build a VPC with "VPC and more" and read the map

**Goal:** see every VPC building block wired together, without typing a command.

### Steps

1. Console → **VPC** → Region **Asia Pacific (Mumbai)** → **Create VPC** → **VPC and more**.
2. Name tag auto-generation: `shopfast-lab1`. IPv4 CIDR: `10.0.0.0/16`. No IPv6.
3. Number of AZs: **2**. Public subnets: **2**. Private subnets: **2**.
4. Customize subnet CIDRs: public `10.0.0.0/24`, `10.0.1.0/24`; private `10.0.16.0/20`, `10.0.32.0/20`.
5. NAT gateways: **None**. VPC endpoints: **S3 Gateway**. DNS options: both ticked.
6. **Create VPC**, then open the new VPC → **Resource map** tab.
7. Answer from the map:
   - How many route tables were created?
   - Which route table has a route to `igw-…`?
   - Which route tables are linked to the S3 endpoint?
8. Open **Subnets**, select a private subnet, read **Available IPv4 addresses**.

### ✅ Expected result

- 1 VPC, 4 subnets, 1 IGW, 1 S3 gateway endpoint, 3 route tables (1 public + 1 per private subnet) plus the main one.
- Only the public route table has `0.0.0.0/0 → igw-…`.
- A private `/20` shows **4,091** available IPs (4,096 − 5).

### 🧹 Cleanup

VPC console → select `shopfast-lab1-vpc` → **Actions → Delete VPC** → type `delete`. This deletes subnets, route tables, IGW and the endpoint with it.

---

## 🟡 Lab 2 (Medium): Build it with the CLI and prove which subnet is public

**Goal:** create the same network by hand and classify subnets by their routes, not their names.

### Steps

```bash
cd code/cli
export AWS_REGION=ap-south-1

# 1. Build VPC, 4 subnets, IGW, route tables (free; no NAT)
./create-shopfast-vpc.sh
# Expected last lines:
#   VPC        vpc-0...
#   Done. Check with: ./show-subnet-types.sh vpc-0...

# 2. Classify subnets by reading route tables
./show-subnet-types.sh <VPC_ID_FROM_STEP_1>
# Expected: 2 x PUBLIC (10.0.0.0/24, 10.0.1.0/24), 2 x ISOLATED (the /20s)
```

3. **Break it on purpose.** Remove the IGW route from the public table:

```bash
RT_PUB=$(aws ec2 describe-route-tables --filters Name=tag:Name,Values=shopfast-lab-rt-public \
  --query 'RouteTables[0].RouteTableId' --output text)
aws ec2 delete-route --route-table-id $RT_PUB --destination-cidr-block 0.0.0.0/0
./show-subnet-types.sh <VPC_ID>
```

4. Predict the output before you run it. Then put the route back:

```bash
IGW_ID=$(aws ec2 describe-internet-gateways --filters Name=tag:Project,Values=shopfast-lab21 \
  --query 'InternetGateways[0].InternetGatewayId' --output text)
aws ec2 create-route --route-table-id $RT_PUB --destination-cidr-block 0.0.0.0/0 --gateway-id $IGW_ID
```

5. **Optional 💰:** run `./cleanup.sh`, then `WITH_NAT=1 ./create-shopfast-vpc.sh` and check that the app subnets now show `PRIVATE-NAT`. Clean up within the hour.

### ✅ Expected result

- After step 3, **all four subnets show ISOLATED**: nothing about the subnet changed except its route. That is the whole definition of "public".
- After step 4, the two public subnets are PUBLIC again.

### 🧹 Cleanup

```bash
./cleanup.sh        # type 'yes'; deletes NAT (if any), subnets, route tables, IGW, VPC, EIPs
aws ec2 describe-vpcs --filters Name=tag:Project,Values=shopfast-lab21 --query 'Vpcs[].VpcId'
# Expected: []
```

---

## 🔴 Lab 3 (Real-world scenario): "The Black Friday NAT"

**Story:** ShopFast's previous engineer built prod with Terraform and `single_nat_gateway = true` "to save money". Last Black Friday AZ-a had trouble and all payments failed. Your job: prove the risk, fix it, and estimate the cost.

### Steps

1. Deploy the lab profile (free):

```bash
cd code/terraform
cp terraform.tfvars.example terraform.tfvars
cp backend.hcl.example backend.hcl     # set your state bucket (see code/terraform/README.md)
terraform init -backend-config=backend.hcl
terraform apply -var az_count=3
```

2. **Design review without spending:** run a plan for the "old prod" settings and read it.

```bash
terraform plan -var az_count=3 -var enable_nat_gateway=true -var single_nat_gateway=true
```

   Look at the three `aws_route.app_egress` entries. Which `nat_gateway_id` does each use?

3. Now plan the fixed design:

```bash
terraform plan -var az_count=3 -var enable_nat_gateway=true -var single_nat_gateway=false
```

4. **Cost estimate** (fill in): 3 NATs × $0.056 × 730 hours = $____ /month, before data. Compare with 1 NAT.
5. **💰 Optional, max 1 hour:** `apply` the fixed design, then run `../cli/show-subnet-types.sh $(terraform output -raw vpc_id)` and confirm each app subnet's NAT is in its own AZ:

```bash
aws ec2 describe-nat-gateways --filter Name=vpc-id,Values=$(terraform output -raw vpc_id) \
  --query 'NatGateways[].[NatGatewayId,SubnetId,State]' --output table
```

6. Write a 3-line note to your "manager": risk, fix, monthly cost.

### ✅ Expected result

- Step 2: all three app routes point to the **same** `aws_nat_gateway.this[0]` → single point of failure in one AZ.
- Step 3: routes point to `this[0]`, `this[1]`, `this[2]` → each AZ independent.
- Step 4: about **$123/month** for 3 NATs vs **$41** for 1 (plus data). The extra ~$82 buys AZ-failure survival.

### 🧹 Cleanup

```bash
terraform destroy -var az_count=3     # type 'yes'
# Expected: "Destroy complete! Resources: N destroyed."
aws ec2 describe-nat-gateways --filter Name=tag:Project,Values=shopfast \
  --query 'NatGateways[?State!=`deleted`].NatGatewayId'
# Expected: []
```

Keep the state bucket if you'll do later modules; it costs cents.

---

Solutions and explanations: **[solutions.md](solutions.md)**
