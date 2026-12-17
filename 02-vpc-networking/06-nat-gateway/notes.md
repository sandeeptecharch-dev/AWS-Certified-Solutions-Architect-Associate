# 2.6 NAT Gateway: ShopFast's outbound-only exit for private servers

| | |
|---|---|
| **Level** | Beginner → Intermediate → Advanced (each part is labelled) |
| **Prerequisites** | [2.3 Subnets](../03-subnets/notes.md), [2.4 Route tables](../04-route-tables/notes.md), [2.5 Internet Gateway](../05-internet-gateway/notes.md); AWS CLI v2 signed in via `aws configure sso` |
| **Estimated cost** | 💰 **NAT gateway is NOT free:** ~$0.056/hour + ~$0.056/GB processed in `ap-south-1` (about $41/month each, before data). Elastic IP: 💰 $0.005/hour, **even after the NAT is deleted** until you release it. Labs 2–3: ~$0.10–0.30 if cleaned up within an hour. Check the [VPC pricing page](https://aws.amazon.com/vpc/pricing/). |
| **Time** | 60 minutes with labs |

**🎓 Learning outcomes.** After this lesson you can:

1. Explain why private servers need a NAT (Network Address Translation) gateway, and why it is outbound-only.
2. Explain why a **zonal** NAT gateway lives in a **public** subnet with a route to the Internet Gateway.
3. Build the classic lab: NAT gateway + Elastic IP + `0.0.0.0/0 → nat` route, then ping from a private instance.
4. Design NAT for high availability: one NAT per AZ, or the **regional NAT gateway**.
5. Cut the NAT bill with VPC gateway endpoints for S3 and DynamoDB.

> ⚠️ The scripts and Terraform in this lesson were written and checked offline (`terraform validate`, shell syntax). They have **not been run against a live AWS account**. Read each script before you run it.

---

## 1. 🎯 Why this matters

> **End-of-season sale, 8:42 PM.** One Availability Zone (AZ) in Mumbai has a networking issue.
> ShopFast's checkout containers run in all three AZs and are healthy. Yet **38% of payments fail**.
> The cause: the team had **one NAT gateway, in AZ-a**. Every private subnet sent its payment API calls through it. When AZ-a struggled, checkout in AZ-b and AZ-c lost the internet too.

A NAT gateway looks like a small box. Put it in one AZ, and it quietly becomes a single point of failure for the whole Region.

---

## 2. 🧠 Simple analogy

The NAT gateway is the **courier desk** of the gated housing society.

| Housing society | AWS |
|---|---|
| Residents in inner buildings with no street entrance | **Private subnets** (app servers, workers) |
| The courier desk, placed next to the main gate | **NAT gateway** in a **public** subnet |
| The desk's own return address printed on every parcel | **Elastic IP** of the NAT |
| The main gate to the road | **Internet Gateway** (lesson 2.5) |
| A resident sends a parcel; the reply comes back to the desk, which hands it to the right flat | **Outbound traffic + its replies** are allowed |
| A stranger can't walk in through the courier desk to visit a flat | **No inbound connections** from the internet |
| One courier desk per building, so a closed desk only affects one building | **One NAT per AZ** |
| A society-wide courier service that opens a counter wherever residents live | **Regional NAT gateway** |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Private subnet:** a subnet with no route to the Internet Gateway (IGW). Its servers have only private IPs, so the internet can't reach them. That's good for security.
- **The problem:** private servers still need to **call out**. They download OS patches, call payment and shipping APIs, pull images and push logs.
- **NAT gateway:** an AWS-managed service that lets private IPv4 resources start connections **to** the internet, while the internet **can't start** connections to them.
- **How it works:** the server sends traffic to the NAT. The NAT swaps the server's private IP (`10.0.16.25`) for its own Elastic IP (`13.235.40.10`), sends it out through the IGW, and maps the reply back.
- **Elastic IP (EIP):** a static public IPv4 address that you own until you release it. The NAT uses it as its "return address."
- **The route that makes it work:** in the **private** route table, add `0.0.0.0/0 → nat-…`.

### 🟡 Intermediate

- **Why the NAT itself sits in a public subnet:** a zonal NAT gateway is a network interface inside one subnet. To reach the internet, **its** subnet needs `0.0.0.0/0 → igw-…`. Put it in a private subnet and it has no way out.
- **Two route tables, two routes:**
  - Private route table: `0.0.0.0/0 → nat-0abc` (servers to NAT)
  - Public route table: `0.0.0.0/0 → igw-0def` (NAT to the internet)
- **Zonal scope:** a classic NAT gateway lives in **one AZ**. AWS makes it redundant *inside* that AZ, but not across AZs.
- **High availability = one NAT per AZ**, and each AZ's private route table points to the NAT **in the same AZ**. This also avoids cross-AZ data charges (~$0.01/GB each way).
- **Outbound-only does not mean secure:** the NAT has no security group. Your security groups and NACLs (Network Access Control Lists) still decide what each server may send.
- **Real-world tip from the lab:** in production, keep a **separate public subnet** for NAT gateways instead of sharing the web server subnet. It keeps the blast radius and IP usage clean.

### 🔴 Advanced

- **Regional NAT gateway (launched Nov 2025):** one NAT gateway ID for the whole VPC. It spans AZs, so you don't build one per AZ yourself. See section 3.1 below.
- **Scale and limits (zonal):** starts at 5 Gbps and scales automatically to 100 Gbps. Each IP supports about **55,000 concurrent connections to one destination** (same IP, port and protocol). Add up to 7 secondary EIPs (8 IPs total) if you hit `ErrorPortAllocation`.
- **Idle timeout:** 350 seconds. Long-lived idle connections are dropped silently; use TCP keepalives.
- **Private NAT gateway:** `connectivity_type = private`, no EIP. Used to reach other VPCs or on-premises networks through a Transit Gateway when CIDRs overlap. Zonal only.
- **NAT instance (old way):** an EC2 instance doing NAT. You must disable the **source/destination check**, patch it and make it highly available yourself. Exam questions still mention it.
- **IPv6:** NAT gateways are for IPv4. Private IPv6 servers use an **egress-only Internet Gateway** (free per hour). NAT64 + DNS64 let IPv6-only servers reach IPv4-only sites through a NAT gateway.

### 3.1 🔴 Regional NAT gateway (verified against AWS docs, Dec 2026)

| | Zonal NAT gateway (traditional) | Regional NAT gateway |
|---|---|---|
| Scope | One AZ | The VPC, spans AZs |
| Public subnet needed | ✅ Yes, you create it | ❌ No, AWS hosts it |
| Route table for the NAT | You manage the public subnet's table | **Created automatically**, with `0.0.0.0/0 → IGW` |
| HA across AZs | Build one per AZ yourself | Built in |
| IPs | You allocate EIPs | **Automatic** mode: AWS manages IPs (or bring your own via IPAM). **Manual** mode: you choose AZs and EIPs |
| Private NAT | ✅ Supported | ❌ Not supported |
| Max IPs per AZ | 8 | 32 |
| Your route | Each AZ's table → its own NAT | Every private table → the one regional NAT ID |

- **Automatic (default) mode:** the NAT watches where your network interfaces are. When a workload appears in a new AZ, it **expands** there; when an AZ has no workloads, it **contracts**.
- **Manual mode:** you say which AZs to cover and which EIPs to use in each (`associate-nat-gateway-address`).
- **Zonal affinity:** traffic from AZ-a leaves through the NAT's presence in AZ-a, so there is no cross-AZ data charge.

**🔎 What the AWS docs add (or differ from a simple summary):**

1. **Expansion is not instant.** It takes about 15–20 minutes on average and **up to 60 minutes** after a workload starts in a new AZ. Until then, that traffic is processed in another AZ, so you pay cross-AZ charges and depend on that AZ for a while.
2. **You still need an Internet Gateway** attached to the VPC. You skip the public *subnet*, not the IGW. The auto-created route table points to it.
3. **Not supported:** private NAT, and "constrained" AZs. The auto-created route table can't be associated with your subnets. Up to 5 regional NAT gateways per VPC.
4. **Moving from zonal to regional resets existing connections.** Plan a maintenance window.
5. **Cost:** you are billed per AZ where it is active, so a regional NAT in 3 AZs costs about the same per hour as three zonal NATs. It saves **effort**, not hourly fees. Confirm on the [pricing page](https://aws.amazon.com/vpc/pricing/).
6. **Exam:** at the time of writing, the regional NAT gateway is not in the SAA-C03 exam guide. Learn it for real projects; for the exam, know zonal NAT well.

Sources: [Regional NAT gateways (AWS docs)](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateways-regional.html), [AWS launch blog](https://aws.amazon.com/blogs/networking-and-content-delivery/introducing-amazon-vpc-regional-nat-gateway), [What's New, 19 Nov 2025](https://aws.amazon.com/about-aws/whats-new/2025/11/aws-nat-gateway-regional-availability).

---

## 4. 🗺️ Architecture diagram

### 4a. The classic lab (Demo VPC)

```mermaid
flowchart LR
  subgraph VPC["Demo VPC 10.0.0.0/16"]
    subgraph PUB["demo-public 10.0.0.0/24 · rt: 0.0.0.0/0 → igw"]
      A["EC2 instance A<br/>public IP"]
      NAT["Demo NAT gateway<br/>EIP 13.235.40.10"]
    end
    subgraph PRIV["demo-private 10.0.16.0/20 · rt demo-private: 0.0.0.0/0 → nat"]
      B["EC2 instance B<br/>10.0.16.25 only"]
    end
  end
  B -- "1. ping google.com" --> NAT
  NAT -- "2. src = 13.235.40.10" --> IGW["Internet Gateway"]
  IGW -- "3." --> NET(("Internet"))
  NET -. "4. reply to EIP, NAT maps back to B" .-> B
```

### 4b. ShopFast production: one NAT per AZ

```mermaid
flowchart TB
  IGW["Internet Gateway"] --> INET(("Payment, shipping,<br/>patch repos"))
  subgraph VPC["shopfast-prod 10.0.0.0/16 · ap-south-1"]
    direction TB
    subgraph AZA["AZ-a"]
      NA["NAT-a (EIP)<br/>nat-public 10.0.3.0/26"] 
      APPA["checkout tasks<br/>app-a 10.0.16.0/20"]
    end
    subgraph AZB["AZ-b"]
      NB["NAT-b (EIP)<br/>nat-public 10.0.3.64/26"]
      APPB["checkout tasks<br/>app-b 10.0.32.0/20"]
    end
    subgraph AZC["AZ-c"]
      NC["NAT-c (EIP)<br/>nat-public 10.0.3.128/26"]
      APPC["checkout tasks<br/>app-c 10.0.48.0/20"]
    end
    S3EP["S3 + DynamoDB<br/>gateway endpoints (free)"]
  end
  APPA --> NA
  APPB --> NB
  APPC --> NC
  NA & NB & NC --> IGW
  APPA & APPB & APPC -. "S3 logs, DynamoDB cart<br/>skip the NAT" .-> S3EP
```

**The concrete example, step by step (checkout in AZ-b):**

| Step | What happens | Why |
|---|---|---|
| 1 | Checkout task `10.0.33.14` calls the payment provider's API | Needs to go out, but has no public IP |
| 2 | `rt-app-b` says `0.0.0.0/0 → nat-b` | Same-AZ NAT, no cross-AZ hop |
| 3 | NAT-b rewrites the source to its EIP `65.1.20.77` | Payment provider allow-lists ShopFast's 3 NAT EIPs |
| 4 | `nat-public` route table sends it to the IGW | That's why the NAT sits in a public subnet |
| 5 | The reply comes back to `65.1.20.77`; NAT-b maps it to `10.0.33.14` | Replies are allowed; new inbound connections are not |
| 6 | The same task writes a receipt to S3 | Goes through the free S3 gateway endpoint, not the NAT |

---

## 5. ⚖️ When to use / when NOT to use

| Need | Use | Not |
|---|---|---|
| Private servers call internet APIs, patch, pull public images | **NAT gateway** | Moving servers to public subnets |
| Production HA across AZs | **One NAT per AZ** or a **regional NAT** | One NAT shared by all AZs |
| New VPC, want the least setup, public NAT only | **Regional NAT (automatic)** | Hand-building 3 NATs + 3 public subnets |
| Partners must allow-list fixed IPs | Zonal NATs with your EIPs, or regional **manual** mode | Automatic mode without BYOIP (IPs can change as it scales) |
| Private traffic to S3 / DynamoDB | **Gateway endpoints** (free) | NAT (you pay per GB) |
| Private traffic to ECR, CloudWatch, SSM, Secrets Manager | **Interface endpoints** (if volume is high) | NAT for terabytes of image pulls |
| Private IPv6 outbound | **Egress-only IGW** | NAT gateway |
| Overlapping CIDRs to another network | **Private NAT gateway** (zonal) | Regional NAT (not supported) |
| A dev sandbox that runs 2 hours a day | NAT created on demand by Terraform, or a small NAT instance | 3 NATs running all month |
| Inbound access to a server | ALB / NLB, or SSM Session Manager for admins | NAT (it never accepts inbound) |

---

## 6. 💻 Hands-on

### 6a. Console (the classic lab, short) 🟢

You need the Demo VPC from earlier lessons: `demo-public` subnet (route to IGW), `demo-private` subnet, route table `demo-private` (local route only), EC2 **A** in public, EC2 **B** in private.

1. **VPC console → NAT gateways → Create NAT gateway.** (NAT gateways are in the **VPC** console, not EC2.)
2. Name `demo-nat`. **Subnet:** `demo-public`. **Connectivity type:** Public. **Availability mode:** Zonal.
3. **Allocate Elastic IP.** Create. Wait ~2 minutes until **Available**.
4. **Route tables → demo-private → Routes → Edit routes → Add route:** `0.0.0.0/0` → NAT gateway → `demo-nat`. Save.
5. Connect to **B** (Session Manager, or hop through A). Run `ping -c 3 google.com`. Replies come back. 🎉
6. 🧹 **Cleanup (do not skip):** delete the NAT → terminate A and B → **release the Elastic IP** → delete the VPC (retry if it says resources are still deleting).

### 6b. AWS CLI 🟡

Full scripts: [`code/cli/`](code/cli/).

```bash
export AWS_REGION=ap-south-1

# Allocate an Elastic IP for the NAT (billed hourly until released)
EIP_ALLOC=$(aws ec2 allocate-address --domain vpc --query AllocationId --output text)
echo $EIP_ALLOC        # Expected: eipalloc-0a1b2c3d4e5f67890

# Create a zonal NAT gateway in the PUBLIC subnet
NAT_ID=$(aws ec2 create-nat-gateway --subnet-id $PUB_SUBNET --allocation-id $EIP_ALLOC \
  --query NatGateway.NatGatewayId --output text)
echo $NAT_ID           # Expected: nat-0a1b2c3d4e5f67890

# Wait until it is available (~1-3 minutes)
aws ec2 wait nat-gateway-available --nat-gateway-ids $NAT_ID
# Expected: no output, returns when State = available

# Send the private subnet's internet traffic to the NAT
aws ec2 create-route --route-table-id $RT_PRIVATE --destination-cidr-block 0.0.0.0/0 --nat-gateway-id $NAT_ID
# Expected: { "Return": true }

# Prove it from instance B (no SSH, via SSM Run Command): its public IP is the NAT's EIP
./code/cli/test-from-b.sh
# Expected: "3 packets transmitted, 3 received" and "Outbound IP seen by the internet: 13.235.40.10"

# Newer: one regional NAT for the whole VPC (no public subnet, automatic mode)
aws ec2 create-nat-gateway --vpc-id $VPC_ID --availability-mode regional
# Expected: JSON with "NatGatewayId": "nat-…" and "AvailabilityMode": "regional"
```

### 6c. Terraform 🔴

Folder: [`code/terraform/`](code/terraform/). One variable switches the design: `nat_mode = "single" | "per_az" | "regional"`.

```hcl
# Zonal: one NAT per AZ, each in its own AZ's public subnet
resource "aws_nat_gateway" "zonal" {
  for_each      = local.zonal_nat_azs                 # 1 AZ for "single", all AZs for "per_az"
  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.nat_public[each.key].id
  tags          = { Name = "${var.name}-nat-${each.key}" }
  depends_on    = [aws_internet_gateway.this]
}

# Regional: one NAT for the VPC, AWS manages AZs and IPs
resource "aws_nat_gateway" "regional" {
  count             = var.nat_mode == "regional" ? 1 : 0
  vpc_id            = aws_vpc.this.id
  availability_mode = "regional"
  tags              = { Name = "${var.name}-nat-regional" }
  depends_on        = [aws_internet_gateway.this]
}

# Each AZ's app route table → the right NAT
resource "aws_route" "app_default" {
  for_each               = local.azs
  route_table_id         = aws_route_table.app[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = local.nat_for_az[each.key]
}
```

---

## 7. 🏭 In production (ShopFast)

**What goes through ShopFast's NAT gateways:**

- **Checkout tasks (ECS)** → payment provider API. The provider allow-lists ShopFast's 3 NAT EIPs.
- **Order workers** → courier/shipping APIs to book pickups and fetch tracking.
- **EC2 build agents and bastion-free servers** → `dnf update` from Amazon Linux repos and npm/PyPI packages.
- **Email worker** → third-party email API for order confirmations.
- **Log shippers** → an external observability SaaS (CloudWatch traffic goes through an interface endpoint instead).

Nothing on the internet can open a connection **into** these servers. Customers come in through CloudFront → ALB only.

### 🔐 Security
- NAT is **outbound-only**, but it is **not a firewall**. It has no security group. Lock down **egress** on each server's security group (e.g. checkout: 443 only).
- For domain allow-lists (only `api.payments.example`), add **AWS Network Firewall** or **Route 53 Resolver DNS Firewall** in front of the NAT.
- **NACLs** on the NAT subnet must allow return traffic on ephemeral ports **1024–65535**.
- Payment partners allow-list the **NAT EIPs**. Treat those EIPs as important: tag them, and never release them by accident.
- Admins use **SSM Session Manager**, not SSH through a NAT. NAT can't do port forwarding.

### 📈 Scalability & HA
- **One NAT per AZ** in a dedicated `nat-public` /26 subnet per AZ, and **one app route table per AZ** pointing to its local NAT. One AZ down = only that AZ's tasks affected, and the ALB already stops sending them traffic.
- New VPCs: consider a **regional NAT** in automatic mode. Keep zonal if partners need fixed, known EIPs per AZ (or use manual mode).
- Watch `ErrorPortAllocation`: a busy checkout calling one payment endpoint can hit 55,000 connections per IP. Add secondary EIPs (and tell the partner to allow-list them first).

### 👀 Monitoring & alerts
- CloudWatch metrics (namespace `AWS/NATGateway`): **`ErrorPortAllocation`** > 0 → page on-call; **`PacketsDropCount`** rising → investigate; **`BytesOutToDestination`** → cost trend; **`ActiveConnectionCount`**.
- **VPC Flow Logs** on the NAT's network interface show *which* private IP sends the most data (find the noisy service).
- **CloudTrail** + EventBridge alert on `DeleteNatGateway`, `ReleaseAddress` and `DeleteRoute` in prod.

### 💰 Cost
- 3 NATs × ~$0.056/hour × 730 hours ≈ **$123/month** before data, plus ~$0.056 for every GB processed.
- **The incident nobody posts about:** ShopFast's NAT bill jumped to **$4,100** in one month. Container image pulls from ECR and log uploads to S3 were going through NAT (≈ 70 TB). Fixes: **S3 + DynamoDB gateway endpoints (free)** and **ECR/CloudWatch interface endpoints**. Next month: $900.
- Dev and staging: one NAT (or none, turned on only when needed). Only prod pays for 3.
- **Release unused EIPs:** $0.005/hour each, even when attached to nothing.
- Use **Cost Explorer** filtered by usage type `NatGateway-Hours` and `NatGateway-Bytes`.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | Symptom | Fix |
|---|---|---|
| NAT gateway placed in a **private** subnet | Private servers still can't reach the internet | Zonal NAT must be in a subnet with `0.0.0.0/0 → igw` |
| Route added to the **public** table instead of the private one | Nothing changes for instance B | `0.0.0.0/0 → nat` goes in the **private** route table |
| One NAT for all AZs in prod | One AZ issue breaks checkout everywhere; cross-AZ charges | NAT per AZ (or regional NAT) |
| App table in AZ-b points to NAT in AZ-a | Hidden AZ dependency + ~$0.01/GB each way | One route table per AZ |
| Deleting the NAT and thinking cleanup is done | EIP still billed $0.005/hour | `aws ec2 release-address` after the NAT is deleted |
| VPC delete fails right after deleting the NAT | `DependencyViolation` | Wait until the NAT is **deleted** (a few minutes), then retry |
| S3 / DynamoDB traffic through NAT | Huge `NatGateway-Bytes` charge | Gateway endpoints (free) |
| Expecting to SSH *into* B through the NAT | Timeout | NAT is outbound only. Use SSM Session Manager or a bastion |
| NACL on the NAT subnet blocks ephemeral ports | Requests leave, replies never arrive | Allow inbound 1024–65535 |
| Expecting regional NAT to cover a new AZ instantly | Cross-AZ traffic for up to an hour | Expected behaviour; pre-warm in manual mode if needed |

---

## 9. 🧪 Practice lab

Three exercises are in [labs.md](labs.md), with answers in [solutions.md](solutions.md). Each ends with a 🧹 cleanup that **deletes the NAT, terminates instances and releases the Elastic IP**.

| Lab | Level | Cost |
|---|---|---|
| 1. Trace the packet and pick the design (paper) | Easy | Free |
| 2. The classic lab: NAT + EIP + route, ping from instance B (CLI) | Medium | 💰 ~$0.10 for one hour |
| 3. ShopFast HA: break a single NAT, fix with per-AZ or regional NAT (Terraform) | Real-world | 💰 ~$0.20–0.30 for one hour |

---

## 10. 🎤 Interview & certification questions

1. **Private EC2 instances must download patches but must not be reachable from the internet. What do you use?** A NAT gateway in a public subnet, and `0.0.0.0/0 → nat` in the private route table.
2. **You added a NAT gateway and a route, but private instances still can't reach the internet. The NAT is in a private subnet. Why?** The NAT itself has no route to an IGW. Move it to a public subnet (or use a regional NAT).
3. **How do you make NAT highly available across 3 AZs?** One NAT per AZ, each AZ's private route table pointing to its own NAT. Or a regional NAT gateway.
4. **The NAT bill is high and most traffic goes to S3. What's the cheapest fix?** An S3 gateway endpoint (free). Traffic to S3 no longer touches the NAT.
5. **NAT instance vs NAT gateway?** NAT instance: you manage it, disable source/destination check, single instance unless you build HA, can use a security group. NAT gateway: managed, scales to 100 Gbps, HA within the AZ, no security group.

---

## 11. 📝 Cheat sheet

Quick revision is in [cheatsheet.md](cheatsheet.md).

---

**Next:** 2.7 Security groups, NACLs & Flow Logs. The NAT lets traffic out; now decide exactly **who** may talk to whom.
