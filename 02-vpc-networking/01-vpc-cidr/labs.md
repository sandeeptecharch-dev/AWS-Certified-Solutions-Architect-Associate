# 2.1 VPC CIDR: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [notes.md](notes.md); Python 3; Terraform ≥ 1.10; AWS CLI v2 signed in with `aws configure sso` (Labs 2–3) |
| **Estimated cost** | **Free.** Lab 1 is local only. Labs 2–3 create a VPC, subnets and a secondary CIDR, which cost nothing (no NAT, no EC2). |
| **Region** | `ap-south-1` (Mumbai) |

**🎓 Outcomes:** do CIDR maths by hand and in code, generate a multi-environment plan, build it in AWS, and rescue a VPC that has no room for pods.

> ⚠️ Run every 🧹 Cleanup anyway. Free resources still count against quotas (5 VPCs per Region by default).

---

## 🟢 Lab 1 (Easy): CIDR by hand

**Goal:** trust your own maths, then check it with a tool.

### Steps

1. On paper, for **`10.0.0.0/16`** (ShopFast prod) and **`192.168.0.0/16`** (the classic slide):
   - a. Free host bits?
   - b. Total addresses?
   - c. First and last address?
   - d. Subnet mask?
   - e. Split into `/24`s: how many, and what is the 3rd one?
   - f. In subnet `10.0.2.0/24`, which 5 IPs can't you use, and how many are left?
   - g. Same questions a–b for `192.168.0.0/24`. Which has more addresses, `/16` or `/24`?
   - h. Under the old classful system, which class would `10.0.0.0/8`, `172.16.0.0/16` and `192.168.1.0/24` be?
   - i. A VPC's IPv6 block is `/56`. How many free bits, and how many addresses?
2. Write `10.0.16.37` in binary by hand. Mark the network and host bits for `/16`.
3. Check everything:

```bash
cd code/cli
python3 ip_to_binary.py 10.0.16.37/16
python3 cidr_calc.py 10.0.0.0/16 --split 24
python3 cidr_calc.py 192.168.0.0/16 --split 24
python3 cidr_calc.py 10.0.2.0/24 --aws-subnet
```

4. Bonus: fill in, then check with `cidr_calc.py`.

| CIDR | Total IPs | Usable in an AWS subnet |
|---|---|---|
| `10.0.0.0/18` | | |
| `10.0.0.0/20` | | |
| `10.0.0.0/26` | | |
| `10.0.0.0/28` | | |
| `10.0.0.0/29` | | |

### ✅ Expected result

Your paper answers match the script output. For `/29`, the script says *"NOT allowed"*.

### 🧹 Cleanup

Nothing to clean: no AWS resources were created.

---

## 🟡 Lab 2 (Medium): Generate the ShopFast plan, then build dev

**Goal:** produce the dev/staging/prod plan with Terraform, prove it has no overlaps, and create the dev layout in AWS.

### Steps

1. Generate the plan (free, no AWS calls):

```bash
cd code/terraform/cidr-plan
terraform init
terraform apply -auto-approve
terraform output plan
```

2. From the output, write down:
   - staging's app subnet in `ap-south-1b`
   - dev's database subnets
   - prod's spare block
3. Prove no `10.x` subnet overlaps another, across all environments:

```bash
terraform output -json plan | python3 -c "
import json,sys
p=json.load(sys.stdin)
print(' '.join(c for env in p.values() for tier in ('public','app','data') for c in env[tier].values()))" \
  | xargs python3 ../../cli/cidr_overlap.py
```

4. Add a **QA** environment without breaking anything:

```bash
terraform apply -auto-approve \
  -var 'environments={prod={vpc_cidr="10.0.0.0/16",az_count=3},staging={vpc_cidr="10.1.0.0/16",az_count=3},dev={vpc_cidr="10.2.0.0/16",az_count=2},qa={vpc_cidr="10.3.0.0/16",az_count=2}}'
```

5. Try a bad value: change qa to `10.3.0.0/20`. What happens?
6. Build the dev layout in AWS (free):

```bash
cd ../../cli
export AWS_REGION=ap-south-1
./create-cidr-lab-vpc.sh
./list-vpc-cidrs.sh
```

### ✅ Expected result

- Step 2: `10.1.32.0/20`; `10.2.64.0/24` and `10.2.65.0/24`; `10.0.128.0/17`.
- Step 3: `OK: 24 CIDRs, no overlaps.`
- Step 4: a `qa` block appears with `10.3.x` subnets.
- Step 5: `Every vpc_cidr must be a valid /16` stops the run.
- Step 6: six subnets; the app `/20`s show **4,091** free IPs, the `/24`s show **251**.

### 🧹 Cleanup

```bash
./create-cidr-lab-vpc.sh --cleanup        # deletes subnets, secondary CIDRs, VPC
cd ../terraform/cidr-plan && rm -rf .terraform .terraform.lock.hcl terraform.tfstate*
```

---

## 🔴 Lab 3 (Real-world scenario): "The acquisition and the full VPC"

**Story:** ShopFast just acquired **QuickCart**. Two problems land on your desk the same day:
1. Security wants a list of every network that clashes before anything is connected.
2. The platform team is moving to EKS and needs pod space in the dev VPC, without touching the `10.x` plan.

### Part A: find the clashes (free, local)

```bash
cd code/cli
cat shopfast-cidrs.txt
python3 cidr_overlap.py --file shopfast-cidrs.txt
```

Add QuickCart's other networks to the file and run again:

```
quickcart-office   192.168.0.0/16
quickcart-vpn      10.0.128.0/17
```

Optional read-only scan of your own account:

```bash
python3 cidr_overlap.py --from-aws ap-south-1
```

### Part B: add EKS pod space (free)

1. Create the dev VPC if you cleaned it up in Lab 2:

```bash
# still in code/cli
./create-cidr-lab-vpc.sh
VPC_ID=$(aws ec2 describe-vpcs --filters Name=tag:Project,Values=shopfast-lab-cidr --query 'Vpcs[0].VpcId' --output text)
```

2. Add the pod range and a pod subnet:

```bash
./add-secondary-cidr.sh $VPC_ID 100.64.0.0/16 ap-south-1a
./list-vpc-cidrs.sh
```

3. Try adding `192.168.0.0/16` as another secondary CIDR. Read the error.
4. Open any route table in the VPC (Console → Route tables). Find the new `local` route.

### ✅ Expected result

- Part A, first run: 1 clash (`prod-mumbai` vs `quickcart-vpc`, identical). After adding the extra networks: 3 clashes, because `quickcart-vpn 10.0.128.0/17` sits inside both `/16`s (**contains**). The office range doesn't clash with the plan.
- Part B: the VPC shows `10.2.0.0/16, 100.64.0.0/16`; the new subnet `100.64.0.0/20` has **4,091** free IPs.
- Step 3 fails: with a `10.x` primary, `192.168.0.0/16` is a restricted secondary.
- Step 4: route tables have two `local` routes, one per CIDR.

### 🧹 Cleanup

```bash
./create-cidr-lab-vpc.sh --cleanup
aws ec2 describe-vpcs --filters Name=tag:Project,Values=shopfast-lab-cidr --query 'Vpcs[].VpcId'
# Expected: []
```

---

Solutions and explanations: **[solutions.md](solutions.md)**
