# 2.2 VPC Foundations: the network ShopFast lives in

| | |
|---|---|
| **Level** | Beginner → Intermediate → Advanced (each part is labelled) |
| **Prerequisites** | [2.1 VPC CIDR](../01-vpc-cidr/notes.md); AWS account with MFA; AWS CLI v2 signed in via `aws configure sso` |
| **Estimated cost** | VPC, subnets, route tables, Internet Gateway: **free**. NAT gateway: 💰 ~$0.056/hour + ~$0.056/GB in `ap-south-1` (check the [pricing page](https://aws.amazon.com/vpc/pricing/)). Public IPv4: 💰 $0.005/hour each. |
| **Time** | 60–90 minutes with labs |

**🎓 Learning outcomes.** After this lesson you can:

1. Explain what a VPC, CIDR block, subnet, route table, Internet Gateway and NAT gateway are, in plain words.
2. Plan a CIDR layout for a 3-tier, 3-AZ application that will not clash with other networks later.
3. Tell a public subnet from a private one by looking only at its route table.
4. Build the ShopFast production VPC with the Console, the CLI and Terraform.
5. Choose between one NAT gateway, one per AZ, or a regional NAT gateway, and justify the cost.

---

## 1. 🎯 Why this matters

> **Black Friday, 9:02 PM.** ShopFast's AZ `ap-south-1a` has a power issue.
> The app servers in AZ-b and AZ-c are healthy, yet every payment fails.
> Why? All three private subnets sent internet traffic through **one NAT gateway, in AZ-a**. When it went, the payment provider became unreachable. 40 minutes of lost orders.

The network is the first thing you build and the hardest thing to change later. A VPC's design decides your security, your availability and a surprising part of your bill.

---

## 2. 🧠 Simple analogy: a gated housing society

| Housing society | AWS | What it does |
|---|---|---|
| The whole gated society, with its own wall | **VPC** | Your private, isolated network in one Region |
| The society's address range (plot numbers 1–65,536) | **CIDR block** `10.0.0.0/16` | The pool of private IP addresses you own |
| Buildings: A-wing, B-wing, C-wing | **Subnets** | Slices of the range, each in one Availability Zone |
| Road signs inside the society | **Route tables** | "To reach X, go via Y" |
| Main gate to the public road | **Internet Gateway (IGW)** | Two-way door between VPC and internet |
| A courier desk: residents send parcels out, but strangers can't walk in | **NAT gateway** | Lets private servers call out; blocks calls in |
| Door guard at each flat | **Security group** | Firewall on each server (lesson 2.7) |

The **clubhouse buildings facing the road** are public subnets. The **residential towers deep inside** are private subnets. The **bank locker room in the basement** is the data subnet.

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **VPC (Virtual Private Cloud):** a logically isolated network in **one Region**. It spans **all AZs** (Availability Zones = separate data centre groups) of that Region.
- **CIDR (Classless Inter-Domain Routing) block:** an IP range written as `address/prefix`. Smaller prefix = bigger range.
  - `/16` = 65,536 addresses · `/20` = 4,096 · `/24` = 256 · `/28` = 16.
  - A VPC can be between `/16` and `/28`. Use **private ranges** (RFC 1918): `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`.
- **Subnet:** a piece of the VPC CIDR that lives in **exactly one AZ**. You put resources (EC2, RDS, ECS tasks) into subnets.
- **AWS reserves 5 IPs in every subnet:** the first four and the last. In `10.0.0.0/24`:
  - `.0` network · `.1` VPC router · `.2` DNS · `.3` future use · `.255` broadcast. So a `/24` gives **251** usable IPs.

### 🟡 Intermediate

- **Route table:** a list of rules: *destination CIDR → target*. Every subnet is associated with exactly one route table.
  - Every route table has a built-in **`local` route** for the VPC CIDR. It can't be deleted. This is why all subnets can reach each other by default.
  - The **main route table** is used by any subnet you forget to associate. Keep it private (no internet route).
- **Internet Gateway (IGW):** a horizontally scaled, highly available, free gateway. One per VPC. It also does 1:1 NAT for instances that have a public IP.
- **Public vs private subnet:** there is no "public" checkbox. A subnet is public **only because its route table has `0.0.0.0/0 → igw-…`**.
- **NAT (Network Address Translation) gateway:** sits in a public subnet with an Elastic IP. Private resources send `0.0.0.0/0 → nat-…`. Outbound only; the internet cannot start a connection in.
  - **Zonal** (classic): lives in one AZ. For high availability you need **one per AZ** and one private route table per AZ.
  - **Regional** (launched Nov 2025): one NAT gateway ID that expands to every AZ with workloads automatically, and needs no public subnet. Good default for new designs; zonal is still needed for private NAT.

### 🔴 Advanced

- **Secondary CIDRs:** you can add up to 4 more IPv4 CIDRs to a VPC later (default quota 5 total). Useful when EKS pods eat all your IPs.
- **IPv6:** AWS gives a `/56` per VPC; every IPv6 address is public, so use an **egress-only Internet Gateway** for private IPv6 subnets.
- **IPAM (IP Address Manager):** hands out non-overlapping CIDRs across all accounts in your AWS Organization. Use it once you have more than a handful of VPCs.
- **VPC Block Public Access:** an account-level switch that blocks IGW traffic for VPCs that should never touch the internet.
- **DNS settings:** `enableDnsSupport` and `enableDnsHostnames` must both be `true` for private hosted zones and interface endpoints (lesson 2.8).

---

## 4. 🗺️ Architecture diagram: ShopFast production VPC

```mermaid
flowchart TB
  Internet((Internet))
  Internet <--> IGW[Internet Gateway]
  subgraph VPC["shopfast-prod VPC · 10.0.0.0/16 · ap-south-1"]
    direction LR
    subgraph AZC["AZ ap-south-1c"]
      direction TB
      PC["Public 10.0.2.0/24<br/>ALB node · NAT-c"]
      AC["App 10.0.48.0/20<br/>ECS tasks"]
      DC["Data 10.0.66.0/24<br/>ElastiCache replica"]
    end
    subgraph AZB["AZ ap-south-1b"]
      direction TB
      PB["Public 10.0.1.0/24<br/>ALB node · NAT-b"]
      AB["App 10.0.32.0/20<br/>ECS tasks"]
      DB["Data 10.0.65.0/24<br/>Aurora reader"]
    end
    subgraph AZA["AZ ap-south-1a"]
      direction TB
      PA["Public 10.0.0.0/24<br/>ALB node · NAT-a"]
      AA["App 10.0.16.0/20<br/>ECS tasks"]
      DA["Data 10.0.64.0/24<br/>Aurora writer"]
    end
  end
  IGW <--> PA & PB & PC
  PA ~~~ AA ~~~ DA
  PB ~~~ AB ~~~ DB
  PC ~~~ AC ~~~ DC
  AA -- "0.0.0.0/0" --> PA
  AB -- "0.0.0.0/0" --> PB
  AC -- "0.0.0.0/0" --> PC
```

**Route tables (the real "rules of the road"):**

| Route table | Associated subnets | Routes |
|---|---|---|
| `rt-public` | 3 public | `10.0.0.0/16 → local` · `0.0.0.0/0 → igw` |
| `rt-app-a` / `-b` / `-c` | app subnet in that AZ | `10.0.0.0/16 → local` · `0.0.0.0/0 → nat` **in the same AZ** |
| `rt-data` | 3 data | `10.0.0.0/16 → local` only. No internet at all. |

**Why the app tier gets `/20` (4,091 IPs per AZ):** ECS on Fargate and EKS give **every task or pod its own IP**. A `/24` runs out during a big scale-out.

---

## 5. ⚖️ When to use / when NOT to use

### Subnet tiers

| Put it in… | When | Examples in ShopFast | Never put here |
|---|---|---|---|
| Public subnet | It must accept connections **from** the internet | ALB, NAT gateway (zonal), bastion (better: SSM) | Databases, app servers |
| Private app subnet | Needs outbound internet, no inbound | ECS/EKS tasks, Lambda in VPC, EC2 workers | Internet-facing load balancers |
| Private data subnet | No internet at all | Aurora, ElastiCache, OpenSearch | Anything that needs package downloads |

### Outbound internet options for private subnets

| Option | Cost | HA | Use when | Avoid when |
|---|---|---|---|---|
| **No egress** + VPC endpoints | Lowest | ✅ | Data tier; workloads only talk to AWS services | You call third-party APIs (payments, email) |
| **1 zonal NAT gateway** | 💰 1× hourly | ❌ single AZ | Dev / test | Production |
| **Zonal NAT per AZ** | 💰 3× hourly | ✅ | Production today, works with every tool | Very tight budgets |
| **Regional NAT gateway** | 💰 billed per active AZ | ✅ automatic | New production VPCs (2025+) | You need private NAT |
| **NAT instance** (EC2) | Cheap, but you run it | ❌ unless you build it | Hobby labs | Anything important |

### VPC design choices

| Choice | Pick A | Pick B |
|---|---|---|
| Default VPC vs custom VPC | Default: quick experiments only | **Custom: anything real** (default VPC has all subnets public) |
| One big VPC vs many VPCs | One per environment per account (prod, staging) | Hundreds of VPCs → Transit Gateway (lesson 2.9) |
| `/16` vs smaller VPC | `/16` for main workloads (room to grow) | `/20`–`/22` for small shared-service VPCs, from IPAM |

---

## 6. 💻 Hands-on, three ways

### 6a. AWS Console (short) 🟢

1. Open **VPC console → Create VPC → "VPC and more"** (Region: Asia Pacific (Mumbai)).
2. Name tag auto-generation: `shopfast-dev`. IPv4 CIDR: `10.0.0.0/16`.
3. Number of AZs: **2** (for a lab). Public subnets: 2. Private subnets: 2.
4. NAT gateways: **None** for the free lab (choose "1 per AZ" only in production 💰).
5. VPC endpoints: **S3 Gateway** (free). DNS hostnames + resolution: **enabled**.
6. Click **Create VPC**. Open the **Resource map** tab to see subnets, route tables and gateways wired together.

### 6b. AWS CLI 🟡

Full script: [`code/cli/create-shopfast-vpc.sh`](code/cli/create-shopfast-vpc.sh). The key steps:

```bash
export AWS_REGION=ap-south-1

# 1. Create the VPC
VPC_ID=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 \
  --tag-specifications 'ResourceType=vpc,Tags=[{Key=Name,Value=shopfast-dev},{Key=Project,Value=shopfast}]' \
  --query 'Vpc.VpcId' --output text)
echo $VPC_ID            # Expected: vpc-0a1b2c3d4e5f67890

# 2. Turn on DNS hostnames (needed for endpoints and private DNS later)
aws ec2 modify-vpc-attribute --vpc-id $VPC_ID --enable-dns-hostnames '{"Value":true}'
# Expected: no output = success

# 3. Create one public subnet in AZ-a
PUB_A=$(aws ec2 create-subnet --vpc-id $VPC_ID --cidr-block 10.0.0.0/24 \
  --availability-zone ap-south-1a --query 'Subnet.SubnetId' --output text)
echo $PUB_A             # Expected: subnet-0123456789abcdef0

# 4. Create and attach the Internet Gateway
IGW_ID=$(aws ec2 create-internet-gateway --query 'InternetGateway.InternetGatewayId' --output text)
aws ec2 attach-internet-gateway --internet-gateway-id $IGW_ID --vpc-id $VPC_ID
# Expected: no output = success

# 5. Public route table: default route to the IGW, then associate
RT_PUB=$(aws ec2 create-route-table --vpc-id $VPC_ID --query 'RouteTable.RouteTableId' --output text)
aws ec2 create-route --route-table-id $RT_PUB --destination-cidr-block 0.0.0.0/0 --gateway-id $IGW_ID
# Expected: { "Return": true }
aws ec2 associate-route-table --route-table-id $RT_PUB --subnet-id $PUB_A
# Expected: { "AssociationId": "rtbassoc-...", "AssociationState": { "State": "associated" } }

# 6. Check: which subnets are public? (route to igw-)
aws ec2 describe-route-tables --filters Name=vpc-id,Values=$VPC_ID \
  --query "RouteTables[?Routes[?starts_with(GatewayId||'','igw-')]].Associations[].SubnetId" --output text
# Expected: subnet-0123456789abcdef0
```

💰 **NAT gateway (paid, production only):**

```bash
# Zonal NAT in the public subnet with an Elastic IP
EIP=$(aws ec2 allocate-address --domain vpc --query AllocationId --output text)
NAT_ID=$(aws ec2 create-nat-gateway --subnet-id $PUB_A --allocation-id $EIP \
  --query 'NatGateway.NatGatewayId' --output text)
aws ec2 wait nat-gateway-available --nat-gateway-ids $NAT_ID   # ~1–2 minutes
# Expected: returns silently when State=available

# Newer option: one regional NAT gateway for all AZs (no public subnet needed)
aws ec2 create-nat-gateway --vpc-id $VPC_ID --availability-mode regional
```

### 6c. Terraform (production-style) 🔴

Full code: [`code/terraform/`](code/terraform/). It builds the 3-tier, 3-AZ ShopFast VPC with variables, tags and remote state.

```hcl
# code/terraform/main.tf (excerpt)
locals {
  name = "${var.project}-${var.environment}"   # shopfast-prod
  azs = slice(data.aws_availability_zones.available.names, 0, var.az_count)
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr          # 10.0.0.0/16
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags = { Name = "${local.name}-vpc" }
}

resource "aws_subnet" "app" {
  count             = var.az_count
  vpc_id            = aws_vpc.this.id
  availability_zone = local.azs[count.index]
  cidr_block        = cidrsubnet(var.vpc_cidr, 4, count.index + 1) # 10.0.16.0/20, 10.0.32.0/20, ...
  tags = { Name = "${local.name}-app-${local.azs[count.index]}", Tier = "app" }
}

# One NAT per AZ in prod, one shared NAT in dev (var.single_nat_gateway)
resource "aws_route" "app_egress" {
  count                  = var.enable_nat_gateway ? var.az_count : 0
  route_table_id         = aws_route_table.app[count.index].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this[var.single_nat_gateway ? 0 : count.index].id
}
```

Run it:

```bash
cd code/terraform
cp terraform.tfvars.example terraform.tfvars   # edit values
terraform init -backend-config=backend.hcl     # remote state in S3
terraform plan  -out tfplan                    # review: ~25 resources (no NAT)
terraform apply tfplan
terraform output app_subnet_ids                # feed these to ECS in module 06
```

> 💡 In real teams you might use the community module `terraform-aws-modules/vpc/aws`. We write it by hand here so you see every piece.

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security

- **Databases never get a route to the internet.** `rt-data` has only the `local` route.
- **No public IPs on app servers.** Set `map_public_ip_on_launch = false` on all non-public subnets.
- **Lock down the default VPC** in every Region (or delete it), and turn on **VPC Block Public Access** in accounts that never need internet ingress.
- **Lock the default security group** (remove all its rules) so nothing lands in it by accident.
- Admin access through **SSM Session Manager**, not a bastion with SSH open to `0.0.0.0/0`.
- **VPC Flow Logs** on every VPC (deep dive in 2.7).

### 📈 Scalability & high availability

- **3 AZs, one subnet per tier per AZ.** Lose one AZ, keep two-thirds of capacity.
- **NAT per AZ** (or regional NAT), and each app route table points at **its own AZ's** NAT. Avoids the Black Friday story above, and avoids cross-AZ data charges.
- **Size for growth:** `/20` app subnets for Fargate/EKS. Leave unused CIDR space for future tiers.
- **Multi-Region:** a second VPC in `ap-southeast-1` with a **non-overlapping** CIDR (`10.1.0.0/16`), so the two can be peered or connected by Transit Gateway later.

### 👀 Monitoring & alerts

| Metric (namespace `AWS/NATGateway`) | Alarm when | Means |
|---|---|---|
| `ErrorPortAllocation` | > 0 for 5 min | NAT ran out of ports to one destination; add IPs |
| `PacketsDropCount` | > 0 sustained | NAT is dropping traffic |
| `BytesOutToDestination` | Sudden spike | Possible data exfiltration, or a chatty service |
| Subnet `AvailableIpAddressCount` (via Lambda/Config) | < 15% | Subnet nearly full; ECS tasks will fail to start |

Also: **CloudTrail** events `CreateRoute`, `ReplaceRoute`, `AttachInternetGateway` → EventBridge → SNS alert to the platform team.

### 💰 Cost

| Item | Price (ap-south-1, check pricing page) | Tip |
|---|---|---|
| VPC, subnets, route tables, IGW | Free | |
| NAT gateway | ~$0.056/hour + ~$0.056/GB processed | 3 NATs ≈ $120/month before data |
| Public IPv4 address | $0.005/hour each (~$3.6/month) | Release unused Elastic IPs |
| Cross-AZ traffic | ~$0.01/GB each way | Keep traffic in-AZ (NAT per AZ) |
| S3 / DynamoDB gateway endpoint | Free | Stops S3 traffic going through NAT |

**ShopFast story:** containers pulled 4 TB/month of images and S3 objects through NAT. Adding the free S3 gateway endpoint plus ECR interface endpoints (lesson 2.8) cut the NAT bill by about 70%.

**Dev/test saving:** `single_nat_gateway = true`, or `enable_nat_gateway = false` and use endpoints. Destroy NATs at night with a scheduled pipeline.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What happens | Fix |
|---|---|---|
| Using `10.0.0.0/16` in **every** VPC | Can't peer or connect after an acquisition or a second Region | Plan CIDRs centrally (spreadsheet or IPAM) |
| `/24` subnets for EKS/Fargate | "Insufficient IP addresses" during scale-out | `/20` or larger app subnets; secondary CIDRs |
| One NAT for all AZs in prod | One AZ issue takes out internet for all | NAT per AZ or regional NAT |
| App subnet routes to NAT in another AZ | Cross-AZ data charges + hidden AZ dependency | Route table per AZ |
| NAT gateway placed in a **private** subnet | Nothing can get out (NAT itself has no IGW route) | Zonal NAT must sit in a public subnet |
| Forgetting a subnet's route table association | Subnet silently uses the **main** route table | Keep main table private; associate explicitly |
| Leaving lab NATs and EIPs running | Surprise bill of ~$40+/month each | Always run 🧹 cleanup; set a Budget alarm |
| Building prod in the default VPC | All subnets public, auto public IPs | Custom VPC via Terraform |
| Thinking a security group can make a subnet "private" | DB still has an internet route | Private = route table, not SG |

---

## 9. 🧪 Practice lab

Three exercises, with steps, expected results and cleanup: **[labs.md](labs.md)**. Solutions: **[solutions.md](solutions.md)**.

| Lab | Level | Cost |
|---|---|---|
| 1. Build a 2-AZ VPC in the Console and read the resource map | Easy | Free |
| 2. Build public + private subnets with the CLI, prove which is public | Medium | Free (NAT step optional 💰) |
| 3. ShopFast scenario: deploy the 3-tier VPC with Terraform, then fix a "Black Friday" NAT design | Real-world | 💰 ~$0.20 if NAT runs 1 hour |

---

## 10. 🎤 Interview & certification questions

**Q1. An EC2 instance in a subnet has a public IP but can't be reached from the internet. Security group allows port 443. What do you check?**
> The subnet's route table: it needs `0.0.0.0/0 → igw-…`, and the IGW must be attached to the VPC. Then the NACL (lesson 2.7) and the OS firewall.

**Q2. Private ECS tasks in three AZs must call a payment API. Design for high availability and low cost.**
> One NAT gateway per AZ in public subnets, one route table per AZ pointing to the local NAT; or one regional NAT gateway. Add S3/DynamoDB gateway endpoints so AWS-bound traffic skips NAT.

**Q3. How many usable IPs are in a `/26` subnet in AWS?**
> 64 − 5 reserved = **59**.

**Q4. Your company acquires a startup whose VPC uses the same CIDR as yours. What are the options?**
> You can't peer overlapping CIDRs. Options: re-IP one side (new VPC + migration), use **PrivateLink** to expose only specific services, or use private NAT gateways to translate between overlapping ranges. Prevent it next time with IPAM.

**Q5. (DevOps Pro) How do you stop teams from creating internet-facing resources in sensitive accounts?**
> SCP (Service Control Policy) denying `ec2:CreateInternetGateway` / `AttachInternetGateway`, plus **VPC Block Public Access**, plus AWS Config rules (e.g. `subnet-auto-assign-public-ip-disabled`) with auto-remediation.

---

## 11. 📝 Cheat sheet

Quick revision: **[cheatsheet.md](cheatsheet.md)**.

Must-remember: **VPC = Region, subnet = AZ · public = route to IGW · NAT = outbound only, lives in public subnet (zonal) · 5 reserved IPs · plan CIDRs once, never overlap.**

---

## ➡️ Next: deep dives on subnets, route tables and the Internet Gateway

This lesson gave you the whole picture. The next three lessons slow down and take one piece at a time, each with its own ShopFast incident:

- [2.3 Subnets](../03-subnets/notes.md): sizing, AZs, and the Diwali "out of IPs" outage.
- [2.4 Route tables](../04-route-tables/notes.md): associations, the main table, longest prefix match.
- [2.5 Internet Gateway](../05-internet-gateway/notes.md): the 4 keys for internet access.

After the deep dives (2.3 to 2.6), **2.7 Security groups, NACLs & Flow Logs** places the **guards**: security groups on each ShopFast service, NACLs as subnet-level fences, and Flow Logs as the CCTV.
