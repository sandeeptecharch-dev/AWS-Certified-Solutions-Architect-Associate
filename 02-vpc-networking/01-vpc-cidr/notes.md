# 2.1 VPC CIDR: planning ShopFast's IP addresses

| | |
|---|---|
| **Level** | Beginner → Intermediate → Advanced (each part is labelled 🟢 🟡 🔴) |
| **Prerequisites** | An AWS account with MFA; AWS CLI v2 signed in with `aws configure sso`; Python 3; Terraform ≥ 1.10 |
| **Estimated cost** | **Free.** CIDR maths, VPCs, secondary CIDRs and subnets cost nothing. Python and the Terraform CIDR plan run on your laptop. 💰 Only VPC IPAM's Advanced tier is billed (per active IP per hour). |
| **Time** | 60–90 minutes with labs |

**🎓 Learning outcomes.** After this lesson you can:

1. Explain why classful A/B/C addressing was replaced by CIDR, and read CIDR notation (base address + prefix) like `10.0.0.0/16`, including the binary behind it.
2. Calculate the number of IPs in any block, and the 5 IPs AWS reserves in every subnet.
3. Choose a VPC CIDR range (RFC 1918, `/16` to `/28`) that will never clash.
4. Split a VPC into public, private-app and database subnets across multiple AZs.
5. Plan for growth: secondary CIDRs, EKS pod space, and non-overlapping ranges for peering, Transit Gateway, VPN and on-premises.
6. Explain how IPv6 CIDRs differ in a VPC (128-bit, `/56`, AWS-allocated, public).
7. Write the ShopFast CIDR plan for dev, staging and prod, and generate it with Terraform.

---

## 1. 🎯 Why this matters

> **ShopFast buys a fast-growing startup, QuickCart.** The plan is to connect the two VPCs on Monday and share customer data.
> On Monday the network team finds both VPCs use **`10.0.0.0/16`**. AWS refuses the peering. Routes can't tell the two networks apart.
> The "1-day integration" becomes a **3-month re-IP migration**.

> **Six months later, Black Friday.** ShopFast's new EKS cluster scales out. Pods hang in `ContainerCreating`: *"failed to assign an IP address"*. The app subnets were `/24`.

Both incidents come from one decision made on day one: **the CIDR plan**. A VPC's primary CIDR can't be changed and subnets can't be resized. Plan once, plan well.

---

## 2. 🧠 Simple analogy: postal addresses in a gated society

| Postal world | IP world | Example |
|---|---|---|
| The whole gated society | **VPC** | ShopFast prod VPC |
| Society code (same for everyone inside) | **Network part** of the address | `10.0` |
| Flat number (unique per home) | **Host part** | `.16.37` |
| "The first 2 parts are fixed" | **Prefix length** | `/16` |
| Buildings: A-wing, B-wing, C-wing | **Subnets** | `10.0.0.0/24`, `10.0.16.0/20` |
| Flats kept for the guard room, meter room… | **5 reserved IPs** per subnet | `.0 .1 .2 .3 .255` |
| Buying the empty plot next door | **Secondary CIDR** | `100.64.0.0/16` |
| The city's land registry | **VPC IPAM** | Hands out unique plots |

**Rule of thumb:** the **bigger** the number after the slash, the **more** is fixed, so the **smaller** the network.

---

## 3. 🔍 Concept explained

### 🟢 3.1 What an IPv4 address is

- **IPv4 address** = **32 bits**, written as **4 octets** (8 bits each) from 0 to 255: `10.0.16.37`.
- Every address has a **network part** (which network) and a **host part** (which device). Routers forward on the network part.
- How each octet becomes binary (bit weights 128, 64, 32, 16, 8, 4, 2, 1):

| Octet | 128 | 64 | 32 | 16 | 8 | 4 | 2 | 1 | Sum |
|---|---|---|---|---|---|---|---|---|---|
| `10` | 0 | 0 | 0 | 0 | 1 | 0 | 1 | 0 | 8+2 |
| `192` | 1 | 1 | 0 | 0 | 0 | 0 | 0 | 0 | 128+64 |
| `168` | 1 | 0 | 1 | 0 | 1 | 0 | 0 | 0 | 128+32+8 |

### 🟢 3.2 Before CIDR: classful addressing (a short history)

Older networking courses taught **classes**. The class fixed how many bits belonged to the network:

| Class | First octet | Network bits | Host bits | Hosts per network |
|---|---|---|---|---|
| A | 1–126 | 8 (`/8`) | 24 | 16,777,216 |
| B | 128–191 | 16 (`/16`) | 16 | 65,536 |
| C | 192–223 | 24 (`/24`) | 8 | 256 |

The problem: only three sizes. A company needing 2,000 addresses got a whole Class B (65,536) and wasted the rest.
**CIDR** (1993) removed the classes. The split can now be **any** number of bits, so networks can be sized to fit. AWS uses CIDR only.

### 🟢 3.3 Reading CIDR notation: base address + prefix

**CIDR (Classless Inter-Domain Routing)** has two parts:

| Part | Example | Meaning |
|---|---|---|
| **Base address** (network address) | `192.168.0.0` | Where the block starts |
| **Prefix** (prefix length) | `/16` | How many of the 32 bits are fixed for the network |

`/16` means: of the 32 bits, the **first 16** are the network (constant for everyone in the VPC), and the remaining **32 − 16 = 16** bits are free for hosts.

```
192.168.0.0/16
11000000.10101000 . 00000000.00000000
|--- 16 network bits ---|--- 16 host bits ---|
     fixed: "192.168"        free: 0.0 → 255.255

Subnet mask = 16 ones then 16 zeros
11111111.11111111.00000000.00000000 = 255.255.0.0
```

**Walk through it octet by octet** (the classic slide):

```
Only the 3rd and 4th octets can change.

Start at the base:   192.168.0.0, 192.168.0.1, 192.168.0.2 ... 192.168.0.255   → 256 addresses
Bump the 3rd octet:  192.168.1.0, 192.168.1.1 ...             192.168.1.255   → 256 more
Keep going:          192.168.2.0 ...                          192.168.2.255
   ...
Last row:            192.168.255.0 ...                        192.168.255.255

256 values in the 4th octet × 256 values in the 3rd octet = 65,536 addresses
```

The visual and the formula give the same answer.

### 🟢 3.4 Calculating the number of IPs

**Formula: total addresses = 2^(total bits − prefix).** For IPv4 that is **2^(32 − prefix)**.

| Example | Free bits | Total addresses |
|---|---|---|
| `192.168.0.0/16` | 32 − 16 = 16 | 2^16 = **65,536** |
| `192.168.0.0/24` | 32 − 24 = 8 | 2^8 = **256** |
| `192.168.0.0/28` | 32 − 28 = 4 | 2^4 = **16** |

**Higher prefix → fewer addresses.** Each +1 on the prefix halves the block.

| CIDR | Mask | Addresses | Usable in an AWS subnet | ShopFast use |
|---|---|---|---|---|
| `/8` | 255.0.0.0 | 16,777,216 | n/a | Company plan `10.0.0.0/8` |
| `/12` | 255.240.0.0 | 1,048,576 | n/a | One Region's pool |
| `/16` | 255.255.0.0 | **65,536** | n/a | One VPC (largest allowed) |
| `/18` | 255.255.192.0 | 16,384 | 16,379 | EKS pod subnet |
| `/20` | 255.255.240.0 | 4,096 | **4,091** | App subnet (containers) |
| `/24` | 255.255.255.0 | 256 | **251** | Public / database subnet |
| `/26` | 255.255.255.192 | 64 | 59 | Small tier |
| `/28` | 255.255.255.240 | 16 | **11** | Smallest AWS subnet |
| `/32` | 255.255.255.255 | 1 | n/a | One IP in a security group rule |

**Mental shortcut:** remember `/24 = 256`. One step down doubles it (`/23` = 512), one step up halves it (`/25` = 128).

### 🟡 3.5 The 5 IPs AWS reserves in every subnet

For subnet `10.0.0.0/24`:

| Address | Reserved for |
|---|---|
| `10.0.0.0` | Network address |
| `10.0.0.1` | VPC router |
| `10.0.0.2` | Amazon-provided DNS (Route 53 Resolver) |
| `10.0.0.3` | Reserved by AWS for future use |
| `10.0.0.255` | Network broadcast (AWS has no broadcast, but still reserves it) |

**Usable = total − 5.** First usable IP is `.4`, last is `.254` → **251**.

### 🟡 3.6 Choosing a VPC CIDR range

- **VPC and subnet size:** **`/16`** (65,536) to **`/28`** (16).
- Use **private ranges (RFC 1918)**. They're never routed on the public internet.
- A range like `10.0.0.0/8` is bigger than AWS allows for one VPC. You take a `/16` (or smaller) **slice** of it: `10.0.0.0/16`, `10.1.0.0/16`, `10.25.0.0/16`…

| Range | Size | Use it when | Watch out |
|---|---|---|---|
| `10.0.0.0/8` | 16.7 million | **Default for companies.** Room for 256 × `/16` VPCs | Check what on-prem already uses |
| `172.16.0.0/12` | 1 million | `10.x` is taken on-prem | Skip `172.17.0.0/16` (Docker's default bridge) |
| `192.168.0.0/16` | 65,536 | Labs and tutorials | Clashes with home Wi-Fi when staff use VPN |

- **Also accepted by AWS:** `100.64.0.0/10` (shared address space) and `198.19.0.0/16`. Great as **secondary** CIDRs.
- The **default VPC** uses `172.31.0.0/16` in every account and Region. Don't build production on it.
- The network address must sit on a boundary: `10.0.0.0/16` ✅, `10.0.5.0/16` ❌.

### 🟡 3.7 Splitting the VPC into subnets across AZs

- A **subnet** is a slice of the VPC CIDR in **exactly one AZ**. Subnets in one VPC can't overlap and can't be resized.
- ShopFast uses **3 tiers × 3 AZs**:
  - **Public** `/24` per AZ: ALB nodes, NAT gateways.
  - **Private app** `/20` per AZ: ECS/EKS tasks. Each Fargate task and EKS pod takes its own IP.
  - **Database** `/24` per AZ: Aurora, ElastiCache. No internet route.
- **Who eats IPs:** EC2 ENIs, Fargate tasks, EKS pods, ALB nodes (≥ 8 free per subnet), RDS, Lambda in VPC, interface endpoints.

### 🔴 3.8 Planning for growth and connectivity

- **Secondary CIDRs:** a VPC can hold up to **5 IPv4 CIDRs** (default quota, adjustable). Every new CIDR gets a `local` route automatically.
  - If the primary is in `10.0.0.0/8`, you **can't** add `172.16.x` or `192.168.x`; `100.64.0.0/10` always works.
- **EKS pod space:** keep nodes in `10.x`, put pods in `100.64.0.0/16` subnets with VPC CNI **custom networking** (`ENIConfig` per AZ).
- **Overlap kills connectivity.** Peering, Transit Gateway and VPN all route by destination CIDR:

| Connection | Works with overlapping CIDRs? | If they overlap |
|---|---|---|
| VPC peering | ❌ Can't be created | Re-IP, or use PrivateLink |
| Transit Gateway | ❌ Route conflict, one side unreachable | Re-IP, or use PrivateLink |
| Site-to-Site VPN / Direct Connect (on-prem) | ❌ Same routing problem | Re-IP, or private NAT |
| AWS PrivateLink | ✅ Exposes one service through an endpoint | The standard workaround |

- **Amazon VPC IPAM:** central pools (company → Region → environment) that hand out non-overlapping CIDRs across AWS Organizations, and audit existing VPCs.

### 🔴 3.9 IPv6 CIDRs in a VPC

| | IPv4 | IPv6 |
|---|---|---|
| Address length | 32 bits (`10.0.16.37`) | **128 bits** (`2406:da1a:8e3:4200::/56`) |
| VPC prefix | `/16` to `/28`, you choose | **`/56`** per VPC; subnets get `/64` |
| Addresses per VPC | up to 65,536 | 2^(128 − 56) = **2^72** ≈ 4.7 × 10^21 |
| Who picks the range | **You** (from RFC 1918) | **AWS allocates it** from Amazon's pool (or you bring your own via IPAM/BYOIP) |
| Private or public | Private: only reachable inside the VPC unless you add NAT or a public IP | **Globally unique and public** by design |
| Outbound-only access | NAT gateway | **Egress-only Internet Gateway** |

- The same formula works: 128 bits − 56 prefix = 72 free bits.
- Because IPv6 addresses are public, **route tables and security groups** decide what is reachable, not the address itself.
- ShopFast runs **dual-stack** on the public ALB (IPv4 + IPv6 for mobile users) and plans everything else in IPv4. Exhaustion isn't an IPv6 problem, so the rest of this lesson focuses on IPv4.

---

## 4. 🗺️ Architecture diagram: the ShopFast CIDR plan

```mermaid
flowchart LR
  CO["ShopFast company range<br/>10.0.0.0/8"] --> M["Mumbai pool<br/>10.0.0.0/12"]
  CO --> S["Singapore pool<br/>10.16.0.0/12"]
  CO --> SH["Shared services<br/>10.100.0.0/16"]
  M --> P["prod VPC<br/>10.0.0.0/16"]
  M --> ST["staging VPC<br/>10.1.0.0/16"]
  M --> D["dev VPC<br/>10.2.0.0/16"]
  S --> DR["prod-dr VPC<br/>10.16.0.0/16"]
  OP["On-prem DC 172.20.0.0/16<br/>Client VPN 172.21.0.0/16"] -. "VPN / Direct Connect" .- M
```

### 📋 ShopFast production CIDR plan (one VPC per environment)

| Environment | VPC CIDR | AZs | Public `/24` (ALB, NAT) | Private app `/20` (ECS/EKS nodes) | Database `/24` (Aurora, Redis) | EKS pods `/18` (secondary `100.64.0.0/16`) | Spare |
|---|---|---|---|---|---|---|---|
| **prod** (Mumbai) | `10.0.0.0/16` | 3 | `10.0.0.0`, `10.0.1.0`, `10.0.2.0` | `10.0.16.0`, `10.0.32.0`, `10.0.48.0` | `10.0.64.0`, `10.0.65.0`, `10.0.66.0` | `100.64.0.0`, `100.64.64.0`, `100.64.128.0` | `10.0.128.0/17` |
| **staging** (Mumbai) | `10.1.0.0/16` | 3 | `10.1.0.0`, `10.1.1.0`, `10.1.2.0` | `10.1.16.0`, `10.1.32.0`, `10.1.48.0` | `10.1.64.0`, `10.1.65.0`, `10.1.66.0` | `100.64.0.0`, `100.64.64.0`, `100.64.128.0` | `10.1.128.0/17` |
| **dev** (Mumbai) | `10.2.0.0/16` | 2 | `10.2.0.0`, `10.2.1.0` | `10.2.16.0`, `10.2.32.0` | `10.2.64.0`, `10.2.65.0` | `100.64.0.0`, `100.64.64.0` | `10.2.128.0/17` |
| **prod-dr** (Singapore) | `10.16.0.0/16` | 3 | `10.16.0.0` … | `10.16.16.0` … | `10.16.64.0` … | `100.64.x` | `10.16.128.0/17` |

**Per-AZ layout inside each VPC** (prod shown, AZ = `ap-south-1a/b/c`):

| Tier | AZ-a | AZ-b | AZ-c | Usable IPs each |
|---|---|---|---|---|
| Public | `10.0.0.0/24` | `10.0.1.0/24` | `10.0.2.0/24` | 251 |
| Private app | `10.0.16.0/20` | `10.0.32.0/20` | `10.0.48.0/20` | 4,091 |
| Database | `10.0.64.0/24` | `10.0.65.0/24` | `10.0.66.0/24` | 251 |
| EKS pods | `100.64.0.0/18` | `100.64.64.0/18` | `100.64.128.0/18` | 16,379 |

> `100.64.0.0/16` is reused in every VPC on purpose. Pods never need to be reached directly from other VPCs; their traffic leaves through the node IPs or a private NAT gateway. The `10.x` ranges never overlap anywhere.

```
10.0.0.0/16  (prod, 65,536)
├── 10.0.0.0/20      small-subnet zone: public /24 × 3   (10.0.3.0 – 10.0.15.255 spare)
├── 10.0.16.0/20     app AZ-a
├── 10.0.32.0/20     app AZ-b
├── 10.0.48.0/20     app AZ-c
├── 10.0.64.0/20     data zone: database /24 × 3          (10.0.67.0 – 10.0.79.255 spare)
├── 10.0.80.0 – 10.0.127.255   spare
└── 10.0.128.0/17    reserved for growth (new tiers, firewall subnets, a 4th AZ)
```

---

## 5. ⚖️ When to use / when NOT to use

### VPC size

| VPC CIDR | Use when | Don't use when |
|---|---|---|
| `/16` | Workload VPCs (prod, staging, dev): 3 AZs × many tiers + containers | You need hundreds of VPCs from a small range |
| `/20`–`/22` | Small shared-services, inspection or egress VPCs | Anything running EKS/Fargate at scale |
| `/24` and smaller | Tiny labs, single-purpose VPCs | Production apps: you will run out |

### Subnet size per tier

| Tier | Recommended | Why | Too small means |
|---|---|---|---|
| Public | `/24` | Only ALB nodes and NAT live here | ALB can't scale (needs ≥ 8 free IPs) |
| Private app | `/20` (or bigger) | 1 IP per task/pod | Black Friday scale-out fails |
| Database | `/24` | Few instances, but room for read replicas and failover | Can't add replicas |
| EKS pods | `/18` in `100.64.0.0/16` | Thousands of pods per AZ | Pods stuck in `ContainerCreating` |

### How to manage the plan

| Method | Good for | Not good for |
|---|---|---|
| Plan file in Git + code review | 1–5 VPCs, one team | Many accounts, many teams |
| Terraform `cidrsubnet()` | Carving subnets inside a VPC, repeatably | Company-wide allocation |
| **VPC IPAM** | 10+ VPCs, AWS Organizations, overlap audits | A single small account (overkill) |

---

## 6. 💻 Hands-on, three ways

### 6a. AWS Console (short) 🟢

1. **VPC console** (Region: Asia Pacific (Mumbai)) → **Create VPC** → **VPC only** → name `shopfast-dev-cidr-lab`, IPv4 CIDR **`10.2.0.0/16`** → Create.
2. **Subnets → Create subnet** → pick the VPC → add `10.2.0.0/24` (AZ a), `10.2.16.0/20` (AZ a), `10.2.64.0/24` (AZ a).
3. Add the **Available IPv4 addresses** column: you'll see **251**, **4,091**, **251**.
4. Try creating `10.9.0.0/24`. Read the error: *"CIDR block is not within the range of the VPC"*.
5. **Your VPCs → Actions → Edit CIDRs → Add new IPv4 CIDR** → `100.64.0.0/16`. Then try `192.168.0.0/16` and read the error.
6. 🧹 Delete the subnets, then the VPC.

### 6b. AWS CLI + Python 🟡

**CIDR maths (local, free):** [`code/cli/`](code/cli/) (Python helpers live next to the shell scripts)

```bash
# An IP in binary, split into network and host bits
python3 code/cli/ip_to_binary.py 10.0.16.37/16
# Expected:
# Binary  : 00001010  00000000  00010000  00100101
# Network : 0000101000000000  (16 bits, fixed)
# Host    : 0001000000100101  (16 bits, free -> 65,536 addresses)

# Size, mask, range of a CIDR
python3 code/cli/cidr_calc.py 10.0.0.0/16
# Expected: Subnet mask 255.255.0.0 · Total addresses 65,536 · Range 10.0.0.0 -> 10.0.255.255

# The 5 reserved IPs in a subnet
python3 code/cli/cidr_calc.py 10.0.0.0/24 --aws-subnet
# Expected: .0 network, .1 router, .2 DNS, .3 future, .255 broadcast · Usable IPs: 251

# Carve the VPC into /20s
python3 code/cli/cidr_calc.py 10.0.0.0/16 --split 20
# Expected: 16 subnets of 4,096 IPs (4,091 usable in AWS): 10.0.0.0/20, 10.0.16.0/20, ...

# Check the company plan for overlaps
python3 code/cli/cidr_overlap.py --file code/cli/shopfast-cidrs.txt
# Expected: CLASH  prod-mumbai 10.0.0.0/16  identical  quickcart-vpc 10.0.0.0/16
```

**Real AWS (free; no gateways):** [`code/cli/`](code/cli/)

```bash
export AWS_REGION=ap-south-1

# Create the dev VPC with 6 subnets (2 AZs x public/app/data)
./code/cli/create-cidr-lab-vpc.sh
# Expected: 10.2.0.0/24 ap-south-1a 251 · 10.2.16.0/20 ap-south-1a 4091 · ...

# List VPC CIDRs and subnet fill levels (read-only)
./code/cli/list-vpc-cidrs.sh

# Add EKS pod space: secondary CIDR + a pod subnet
./code/cli/add-secondary-cidr.sh <VPC_ID> 100.64.0.0/16 ap-south-1a
# Expected: State: associated · Subnet: subnet-0... 100.64.0.0/20 4091

# Raw commands behind the scripts
aws ec2 create-vpc --cidr-block 10.2.0.0/16                         # new VPC
aws ec2 create-subnet --vpc-id <VPC_ID> --cidr-block 10.2.16.0/20 --availability-zone ap-south-1a
aws ec2 associate-vpc-cidr-block --vpc-id <VPC_ID> --cidr-block 100.64.0.0/16
aws ec2 describe-subnets --filters Name=vpc-id,Values=<VPC_ID> \
  --query 'Subnets[].[CidrBlock,AvailableIpAddressCount]' --output table

# 🧹 Cleanup
./code/cli/create-cidr-lab-vpc.sh --cleanup
```

### 6c. Terraform 🔴

**The whole ShopFast plan, computed with no AWS calls:** [`code/terraform/cidr-plan/main.tf`](code/terraform/cidr-plan/main.tf)

```hcl
variable "environments" {
  default = {
    prod    = { vpc_cidr = "10.0.0.0/16", az_count = 3 }
    staging = { vpc_cidr = "10.1.0.0/16", az_count = 3 }
    dev     = { vpc_cidr = "10.2.0.0/16", az_count = 2 }
  }
}

locals {
  # cidrsubnet(base, newbits, netnum):  /16 + 8 = /24,  /16 + 4 = /20,  /16 + 2 = /18
  plan = {
    for env, e in var.environments : env => {
      public = { for i in range(e.az_count) : var.azs[i] => cidrsubnet(e.vpc_cidr, 8, i) }      # x.x.0-2.0/24
      app    = { for i in range(e.az_count) : var.azs[i] => cidrsubnet(e.vpc_cidr, 4, i + 1) }  # x.x.16/32/48.0/20
      data   = { for i in range(e.az_count) : var.azs[i] => cidrsubnet(e.vpc_cidr, 8, 64 + i) } # x.x.64-66.0/24
      pods   = { for i in range(e.az_count) : var.azs[i] => cidrsubnet(var.pods_cidr, 2, i) }   # 100.64.0/64/128.0/18
      spare  = cidrsubnet(e.vpc_cidr, 1, 1)                                                      # x.x.128.0/17
    }
  }
}
```

```bash
cd code/terraform/cidr-plan
terraform init && terraform apply -auto-approve      # free: no provider, no AWS calls
terraform output plan
# Expected (prod part):
#   "app"  = { "ap-south-1a" = "10.0.16.0/20", "ap-south-1b" = "10.0.32.0/20", "ap-south-1c" = "10.0.48.0/20" }
#   "data" = { "ap-south-1a" = "10.0.64.0/24", ... }
#   "pods" = { "ap-south-1a" = "100.64.0.0/18", ... }
```

**Adding EKS pod space to a real VPC:**

```hcl
resource "aws_vpc_ipv4_cidr_block_association" "pods" {
  vpc_id     = aws_vpc.this.id
  cidr_block = "100.64.0.0/16"
}

resource "aws_subnet" "pods" {
  count             = 3
  vpc_id            = aws_vpc_ipv4_cidr_block_association.pods.vpc_id
  cidr_block        = cidrsubnet("100.64.0.0/16", 2, count.index) # /18 per AZ
  availability_zone = local.azs[count.index]
  tags              = { Name = "shopfast-prod-pods-${local.azs[count.index]}", Tier = "pods" }
}
```

**Advanced: VPC IPAM** ([`code/terraform/ipam/main.tf`](code/terraform/ipam/main.tf)): company pool `10.0.0.0/8` → Mumbai pool `10.0.0.0/12` → a VPC that asks for "any free `/16`" (`ipv4_ipam_pool_id` + `ipv4_netmask_length = 16`). 💰 Free tier is free; destroy after the lab.

Quick checks in `terraform console`:

```hcl
> cidrsubnet("192.168.0.0/16", 8, 2)      # "192.168.2.0/24"  (the slide's 3rd column)
> cidrhost("10.0.16.0/20", 4)             # "10.0.16.4"       (first usable IP in AWS)
> cidrnetmask("10.0.0.0/20")              # "255.255.240.0"
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security

- All VPCs use **`10.0.0.0/8`** private space. Only ALBs and NAT gateways have public IPs.
- A clean plan means clear rules: *"Aurora accepts 5432 only from the app subnets `10.0.16.0/20`, `10.0.32.0/20`, `10.0.48.0/20`"*. A messy plan leads to lazy `10.0.0.0/8` or `0.0.0.0/0` rules.
- Use **`/32`** for one trusted partner IP, never a whole range "to be safe".
- Database subnets sit in a known block (`10.0.64.0/20`), so audits can prove nothing else talks to them.

### 📈 Scalability & high availability

- **Same layout in every AZ**, so losing one AZ never means losing "the big subnet".
- **Size for peak:** ~3,000 tasks per AZ on sale day → `/20` app subnets; pods get `/18`s in `100.64.0.0/16`.
- **Multi-Region:** Mumbai `10.0.0.0/12` and Singapore `10.16.0.0/12` never overlap, so DR VPCs can be peered or joined by Transit Gateway.
- **Hybrid:** on-prem `172.20.0.0/16` and Client VPN `172.21.0.0/16` sit outside the cloud plan, so VPN and Direct Connect routes stay clean.

### 👀 Monitoring & alerts

| What | How | Alarm when |
|---|---|---|
| Subnet IP exhaustion | Scheduled Lambda reads `AvailableIpAddressCount` → CloudWatch custom metric | < 15% free |
| Pool usage | VPC IPAM utilization metrics in CloudWatch | > 80% |
| New or changed CIDRs | CloudTrail `CreateVpc`, `AssociateVpcCidrBlock` → EventBridge → SNS | Any event outside the pipeline |
| Overlaps | `cidr_overlap.py --from-aws` in CI, or IPAM compliance view | Any clash |

### 💰 Cost

| Item | Cost |
|---|---|
| VPC CIDRs, secondary CIDRs, subnets | Free |
| Python / Terraform calculators | Free (local) |
| VPC IPAM Free tier | Free |
| VPC IPAM Advanced tier | 💰 per active IP per hour ([pricing](https://aws.amazon.com/vpc/pricing/)) |
| Re-IP project after an overlap | 💰💰💰 weeks of engineering + migration risk |

**Cheapest tip in this course:** spend 30 minutes on the CIDR plan before the first `terraform apply`.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What happens | Fix |
|---|---|---|
| **Too small a range** (`/24` VPC, `/24` app subnets) | Can't add tiers; Fargate/EKS scale-out fails | `/16` VPC, `/20` app subnets |
| **Overlapping CIDRs** (`10.0.0.0/16` everywhere) | No peering, no Transit Gateway, VPN clashes | Company plan in Git, or IPAM |
| **No room for EKS pods** | Pods stuck in `ContainerCreating` | `100.64.0.0/16` secondary + custom networking |
| VPC in `192.168.0.0/16` | Remote staff on Client VPN can't reach it (home Wi-Fi clash) | Use `10.x` |
| Using `172.17.0.0/16` | Docker bridge conflict | Skip that block |
| Building on the default VPC `172.31.0.0/16` | Same CIDR in every account and Region, can't be peered | Custom VPC per environment |
| Forgetting the 5 reserved IPs | A `/28` gives 11, not 16; ALB needs 8 free | Plan with usable counts |
| Hand-typed subnet CIDRs | `InvalidSubnet.Conflict` mid-deploy | Generate with `cidrsubnet()` |
| No spare space | Next tier or 4th AZ doesn't fit | Keep a `/17` spare |
| Forgetting on-prem ranges in the plan | VPN routes collide on go-live day | Add on-prem and VPN ranges to the plan file |

---

## 9. 🧪 Practice lab

Three exercises with steps, expected results and cleanup: **[labs.md](labs.md)**. Solutions: **[solutions.md](solutions.md)**.

| Lab | Level | Cost |
|---|---|---|
| 1. CIDR by hand: decode `10.0.0.0/16` and the slide's `192.168.0.0/16`, check with Python | Easy | Free (local) |
| 2. Generate the dev/staging/prod plan with Terraform, then build the dev layout in AWS | Medium | Free |
| 3. "The acquisition and the full VPC": find overlaps, then add EKS pod space with a secondary CIDR | Real-world | Free |

---

## 10. 🎤 Interview & certification questions

**Q1. How many usable IPs does AWS give you in a `/27` subnet?**
> 2^(32−27) = 32, minus 5 reserved = **27**.

**Q2. What is the largest and smallest VPC CIDR?**
> Largest `/16` (65,536 IPs), smallest `/28` (16 IPs, 11 usable in a subnet).

**Q3. Your EKS cluster can't schedule pods: "insufficient IP addresses". The VPC is `10.0.0.0/16` and fully carved. Fix it without downtime.**
> Associate a secondary CIDR (`100.64.0.0/16`), create pod subnets in it per AZ, enable VPC CNI custom networking with an `ENIConfig` per AZ. Nodes keep running.

**Q4. Two VPCs both use `10.0.0.0/16`. One service in VPC B must be reachable from VPC A. Options?**
> Peering and Transit Gateway won't work. Expose the service with **AWS PrivateLink** (endpoint service behind an NLB), or translate with a private NAT gateway. Long term, re-IP one VPC.

**Q5. How is a VPC's IPv6 CIDR different from its IPv4 CIDR?**
> IPv6 is 128-bit, the VPC gets a fixed `/56` (2^72 addresses) **allocated by AWS** (or BYOIP), and the addresses are globally unique and public. Use an egress-only Internet Gateway for outbound-only IPv6.

**Q6. (DevOps Pro) How do you guarantee 200 teams across 60 accounts never create overlapping VPCs?**
> **VPC IPAM** with AWS Organizations: top pool → Regional pools shared via RAM, allocation rules (fixed `/16`), and an SCP or Config rule that requires IPAM-allocated CIDRs on `CreateVpc`.

---

## 11. 📝 Cheat sheet

Quick revision: **[cheatsheet.md](cheatsheet.md)**.

Must-remember: **CIDR = base address + prefix · IPs = 2^(32 − prefix) · higher prefix = fewer IPs · usable = total − 5 · VPC `/16` to `/28` · RFC 1918: `10/8`, `172.16/12`, `192.168/16` · `/20` app, `/24` public and DB · `100.64.0.0/16` for pods · IPv6 = 128-bit, /56 per VPC, AWS-allocated, public · never overlap.**

---

## ➡️ Next topic: 2.2 VPC foundations: subnets, route tables, IGW and NAT

You now have addresses for every ShopFast server. Next, you turn those subnets into a working network: **route tables** that make a subnet public or private, the **Internet Gateway** as the main gate, and **NAT gateways** so private containers can reach payment APIs. Ready in [`../02-vpc-foundations/notes.md`](../02-vpc-foundations/notes.md).

After that: deep dives on **2.3 Subnets**, **2.4 Route tables**, **2.5 Internet Gateway** and **2.6 NAT Gateway** (outbound-only internet for private servers), **2.7 Security groups, NACLs & Flow Logs** (who may talk to the orders database), **2.8 VPC endpoints & PrivateLink**, **2.9 Peering, Transit Gateway & hybrid** (VPN, Direct Connect), **2.10 Route 53**.
