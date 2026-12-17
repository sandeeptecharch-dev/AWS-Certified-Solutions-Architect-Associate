# 2.3 Subnets: giving every ShopFast server the right home

| | |
|---|---|
| **Level** | Beginner → Intermediate → Advanced (each part is labelled) |
| **Prerequisites** | [2.1 VPC CIDR](../01-vpc-cidr/notes.md), [2.2 VPC foundations](../02-vpc-foundations/notes.md); AWS CLI v2 signed in via `aws configure sso` |
| **Estimated cost** | Subnets are **free**. Public IPv4 addresses: 💰 $0.005/hour each. Labs in this lesson are free if you follow the 🧹 cleanup. |
| **Time** | 45 minutes with labs |

**🎓 Learning outcomes.** After this lesson you can:

1. Explain what a subnet is and why it lives in exactly one Availability Zone.
2. Size a subnet correctly, remembering the 5 IPs AWS keeps.
3. Decide which ShopFast component goes in a public, private app or private data subnet.
4. Create subnets with the Console, the CLI and Terraform.

---

## 1. 🎯 Why this matters

> **Diwali sale, 8:00 PM.** Traffic jumps 6×. ECS (Elastic Container Service) tries to start 300 more checkout containers.
> They fail with `insufficient free addresses in subnet`. The app subnets were `/24`: only **251 usable IPs** each.
> Customers see "Try again later" for 25 minutes while the team creates bigger subnets in a hurry.

A subnet is small and boring, until it runs out of room or sits in the wrong place.

---

## 2. 🧠 Simple analogy

The VPC is a **gated housing society**. Subnets are the **buildings** inside it.

| Housing society | AWS |
|---|---|
| Plot numbers 1–65,536 of the whole society | VPC CIDR `10.0.0.0/16` |
| One building and its flat numbers | Subnet `10.0.16.0/20` |
| A building stands on one piece of land | A subnet sits in **one AZ** |
| Shop-front building facing the main road | **Public** subnet (load balancer) |
| Residential tower deep inside | **Private app** subnet (containers) |
| Bank vault in the basement | **Private data** subnet (database) |
| Flats kept for the watchman, lift room, etc. | **5 reserved IPs** in every subnet |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Subnet:** a slice of the VPC's IP range (CIDR, Classless Inter-Domain Routing) where you launch resources: EC2 servers, ECS tasks, RDS databases, load balancers.
- **One subnet = one AZ.** An AZ (Availability Zone) is a separate data centre group in a Region. A subnet can't span two AZs. For high availability you make **one subnet per tier per AZ**.
- **Size by prefix.** `/24` = 256 IPs, `/20` = 4,096, `/28` = 16 (smallest allowed). A subnet must fit inside the VPC CIDR and must not overlap another subnet.
- **AWS keeps 5 IPs in every subnet.** In `10.0.0.0/24`: `.0` network, `.1` VPC router, `.2` DNS, `.3` reserved for future, `.255` broadcast. So `/24` = **251 usable**.

### 🟡 Intermediate

- **Public vs private is not a setting.** A subnet is public only because its **route table** has `0.0.0.0/0 → Internet Gateway`. (Lessons 2.4 and 2.5.)
- **Auto-assign public IPv4** is a subnet setting. When on, new EC2 instances get a public IP. Keep it **off** everywhere except where you really need it. 💰 Every public IPv4 costs $0.005/hour.
- **Three tiers** is the standard production pattern:

| Tier | Gets internet? | ShopFast resources |
|---|---|---|
| Public | In and out (via IGW) | ALB (Application Load Balancer), NAT gateway |
| Private app | Out only (via NAT) | ECS checkout and catalogue tasks, Lambda in VPC |
| Private data | None | Aurora (orders), ElastiCache (cache) |

- **Why the app tier is big:** ECS on Fargate and EKS give **every task or pod its own IP**. That's why ShopFast uses `/20` (4,091 usable) for app subnets.

### 🔴 Advanced

- **AZ name vs AZ ID:** `ap-south-1a` in your account may be a different physical AZ in another account. Use the **AZ ID** (`aps1-az1`) when two accounts must line up.
- **Subnet CIDRs can't be resized.** To grow, add a secondary VPC CIDR and create new subnets (lesson 2.1).
- **IPv6:** each subnet gets a `/64`. You can even make IPv6-only subnets.
- **Shared subnets (AWS RAM, Resource Access Manager):** a network account owns the subnets and shares them with app accounts. Common in large companies.

---

## 4. 🗺️ Architecture diagram: ShopFast subnets in 3 AZs

```mermaid
flowchart TB
  subgraph VPC["shopfast-prod VPC 10.0.0.0/16 · ap-south-1"]
    direction LR
    subgraph A["AZ ap-south-1a"]
      direction TB
      PA["🟠 public-a 10.0.0.0/24<br/>ALB node, NAT"]
      AA["🟢 app-a 10.0.16.0/20<br/>ECS checkout tasks"]
      DA["🟣 data-a 10.0.64.0/24<br/>Aurora writer"]
    end
    subgraph B["AZ ap-south-1b"]
      direction TB
      PB["🟠 public-b 10.0.1.0/24"]
      AB["🟢 app-b 10.0.32.0/20"]
      DB["🟣 data-b 10.0.65.0/24<br/>Aurora reader"]
    end
    subgraph C["AZ ap-south-1c"]
      direction TB
      PC["🟠 public-c 10.0.2.0/24"]
      AC["🟢 app-c 10.0.48.0/20"]
      DC["🟣 data-c 10.0.66.0/24<br/>ElastiCache replica"]
    end
  end
  PA --> AA --> DA
  PB --> AB --> DB
  PC --> AC --> DC
```

**The concrete example: one checkout request.**

1. A customer hits the **ALB** in `public-a` (`10.0.0.25`).
2. The ALB forwards to an **ECS task** in `app-b` (`10.0.33.140`).
3. The task writes the order to **Aurora** in `data-a` (`10.0.64.10`).

All three talk freely because every subnet shares the VPC's `local` route. Only the ALB can be reached from the internet.

---

## 5. ⚖️ When to use / when NOT to use

| Question | Do this | Not this |
|---|---|---|
| Where does the database go? | Private data subnet, in 2+ AZs | Public subnet "so I can connect from my laptop" |
| How big should app subnets be? | `/20` or bigger for containers | `/24` when tasks or pods get their own IP |
| How many AZs? | 3 for production, 2 for dev | 1 AZ (one outage = full outage) |
| Need to SSH to a private server? | SSM Session Manager (no public IP) | A public subnet with port 22 open |
| Subnet for a load balancer? | `/24` public; ALB needs at least `/27` with 8 free IPs | `/28` (too tight when the ALB scales) |
| Default VPC subnets? | Quick experiments only | Production (all default subnets are public) |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **VPC console → Subnets → Create subnet.** Pick your lab VPC.
2. Name `shopfast-lab-app-a`, AZ `ap-south-1a`, IPv4 CIDR `10.0.16.0/20`.
3. Click **Add new subnet** and repeat for `app-b`, `ap-south-1b`, `10.0.32.0/20`.
4. **Create subnet.** Select one and read **Available IPv4 addresses**: **4091**.
5. **Actions → Edit subnet settings**: confirm **Auto-assign public IPv4** is **off**.

### 6b. AWS CLI 🟡

Full script: [`code/cli/create-subnets.sh`](code/cli/create-subnets.sh).

```bash
export AWS_REGION=ap-south-1

# Create a private app subnet in AZ-a (VPC_ID from lesson 2.2 or the script)
aws ec2 create-subnet --vpc-id $VPC_ID --cidr-block 10.0.16.0/20 \
  --availability-zone ap-south-1a --query 'Subnet.[SubnetId,AvailableIpAddressCount]' --output text
# Expected: subnet-0a1b2c3d4e5f67890   4091

# Try a subnet that overlaps app-a: AWS refuses it
aws ec2 create-subnet --vpc-id $VPC_ID --cidr-block 10.0.20.0/24 --availability-zone ap-south-1b
# Expected: An error occurred (InvalidSubnet.Conflict) ... conflicts with another subnet

# List every subnet with AZ, CIDR, free IPs and public-IP setting
aws ec2 describe-subnets --filters Name=vpc-id,Values=$VPC_ID \
  --query 'Subnets[].[Tags[?Key==`Name`]|[0].Value,AvailabilityZone,CidrBlock,AvailableIpAddressCount,MapPublicIpOnLaunch]' --output table
# Expected: a table, e.g. | shopfast-lab-app-a | ap-south-1a | 10.0.16.0/20 | 4091 | False |

# Turn ON auto-assign public IP for a public subnet only
aws ec2 modify-subnet-attribute --subnet-id $PUB_A --map-public-ip-on-launch
# Expected: no output = success
```

Free-IP watcher (a small Python helper): [`code/cli/subnet_ip_usage.py`](code/cli/subnet_ip_usage.py). It warns when any subnet is more than 80% used.

### 6c. Terraform 🔴

Folder: [`code/terraform/`](code/terraform/). Subnets are built from one map, so adding an AZ is one line.

```hcl
# Every tier x AZ combination becomes one subnet
locals {
  subnets = merge([
    for tier, cfg in var.tiers : {
      for i, az in var.azs : "${tier}-${substr(az, -1, 1)}" => {
        tier = tier
        az   = az
        cidr = cfg.cidrs[i]
      }
    }
  ]...)
}

resource "aws_subnet" "this" {
  for_each          = local.subnets
  vpc_id            = aws_vpc.this.id
  availability_zone = each.value.az
  cidr_block        = each.value.cidr

  # Only real public subnets hand out public IPs (and they still cost money)
  map_public_ip_on_launch = false

  tags = { Name = "${var.name}-${each.key}", Tier = each.value.tier }
}
```

```bash
terraform init -backend-config=backend.hcl && terraform plan
# Expected: Plan: 11 to add (1 VPC + 9 subnets + locked default SG), 0 to change, 0 to destroy.
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- Databases live **only** in data subnets. Those subnets have no internet route at all.
- Auto-assign public IP is **off** on every subnet. The ALB gets its public IPs on its own.
- Tag each subnet with `Tier=public|app|data`. Security tools and IAM conditions can then filter by tier.

### 📈 Scalability & HA
- 3 AZs × 3 tiers = 9 subnets. Lose one AZ, and two thirds of capacity keeps serving.
- App subnets are `/20` so ECS can scale from 60 to 3,000+ tasks during a sale.
- Leave free space in the VPC (ShopFast keeps `10.0.128.0/17` spare) for future tiers.

### 👀 Monitoring & alerts
- Alarm when a subnet's free IPs fall below 20%. Run `subnet_ip_usage.py` on a schedule, or use **VPC IPAM** utilisation metrics.
- Watch ECS service events for `insufficient free addresses`.

### 💰 Cost
- Subnets are free. Public IPv4 addresses are not: 💰 $0.005/hour ≈ $3.60/month each.
- Cross-AZ traffic costs ~$0.01/GB each way. Keep chatty services and their cache in the same AZ where you can.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What happens | Fix |
|---|---|---|
| `/24` app subnets for containers | Tasks fail to launch at peak | `/20` or larger; add secondary CIDR if needed |
| Everything in one AZ | One AZ outage = full outage | One subnet per tier per AZ |
| Database in a public subnet | One SG mistake exposes customer data | Data subnets with no internet route |
| Forgetting the 5 reserved IPs | `/28` gives 11 IPs, not 16 | Do the maths: 2^(32−prefix) − 5 |
| Auto-assign public IP left on | Surprise public IPs and a surprise bill | Turn it off by default |
| Thinking "public" is a subnet checkbox | Confusion when a "public" subnet can't reach internet | Check the route table (lesson 2.4) |

---

## 9. 🧪 Practice lab

Three exercises from easy to real-world are in [labs.md](labs.md), with answers in [solutions.md](solutions.md). Every lab ends with a 🧹 cleanup.

---

## 10. 🎤 Interview & certification questions

1. **Your ECS service can't start new tasks: "insufficient free addresses". What do you do?**
   Short term: add a new, bigger subnet (from free VPC space or a secondary CIDR) to the service. Long term: size app subnets at `/20` or larger.
2. **Can one subnet cover two AZs?** No. A subnet lives in exactly one AZ. Create one per AZ.
3. **How many usable IPs in a `/26`?** 64 − 5 = **59**.
4. **What makes a subnet "public"?** Its route table has `0.0.0.0/0` pointing to an Internet Gateway. Nothing else.
5. **Two accounts must deploy into the "same" AZ. How?** Match on **AZ ID** (`aps1-az1`), not AZ name.

---

## 11. 📝 Cheat sheet

Quick revision is in [cheatsheet.md](cheatsheet.md).

---

**Next:** [2.4 Route tables](../04-route-tables/notes.md) decide where traffic from each subnet goes.
