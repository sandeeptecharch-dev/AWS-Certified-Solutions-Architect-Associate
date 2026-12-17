# 2.5 Internet Gateway: ShopFast's main gate to the internet

| | |
|---|---|
| **Level** | Beginner → Intermediate → Advanced (each part is labelled) |
| **Prerequisites** | [2.3 Subnets](../03-subnets/notes.md), [2.4 Route tables](../04-route-tables/notes.md); AWS CLI v2 signed in via `aws configure sso` |
| **Estimated cost** | Internet Gateway: **free**. Data out to the internet: 💰 ~$0.1093/GB in `ap-south-1` after the first 100 GB/month. Public IPv4: 💰 $0.005/hour each. Lab 3 web server: 💰 ~$0.02 for one hour. |
| **Time** | 45 minutes with labs |

**🎓 Learning outcomes.** After this lesson you can:

1. Explain what an Internet Gateway (IGW) does and what it does not do.
2. List the **4 keys** a server needs to be reachable from the internet.
3. Choose between IGW, NAT gateway and egress-only IGW.
4. Create, attach and route an IGW with the Console, the CLI and Terraform.

---

## 1. 🎯 Why this matters

> **Launch day, 10:00 AM.** ShopFast's marketing team needs a new campaign landing page on EC2 in the public subnet.
> The VPC has an IGW. The route table has `0.0.0.0/0 → igw`. The security group allows port 80. Still: **"This site can't be reached."**
> The cause: the instance had **no public IP**. Auto-assign was off, and no Elastic IP was attached. The IGW had no address to translate to.

An IGW is simple. Most "internet doesn't work" tickets are about the **other three keys**.

---

## 2. 🧠 Simple analogy

The IGW is the **main gate** of the gated housing society.

| Housing society | AWS |
|---|---|
| The main gate to the public road | **Internet Gateway** |
| Only one main gate per society | **One IGW per VPC** |
| Road signs that point to the gate | **Route** `0.0.0.0/0 → igw` |
| A flat's public postal address that visitors can use | **Public IP / Elastic IP** |
| The gate guard swaps "Flat B-204" with the public address on every letter | **1:1 NAT** (IGW maps public IP ↔ private IP) |
| The door guard at the flat | **Security group** |
| A "residents only, no visitors" gate | **Egress-only IGW** (IPv6, outbound only) |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Internet Gateway (IGW):** a VPC component that connects your VPC to the internet. Traffic goes **both ways**: in and out.
- **One IGW per VPC**, and one VPC per IGW. You **create** it, then **attach** it.
- **Managed by AWS:** highly available, scales on its own, no bandwidth limit, nothing to patch. And it is **free**.
- **The 4 keys for internet access** (all must be true):
  1. An IGW is **attached** to the VPC.
  2. The subnet's route table has **`0.0.0.0/0 → igw-…`**.
  3. The resource has a **public IPv4** (or Elastic IP) or an IPv6 address.
  4. **Security group and NACL** (Network Access Control List) allow the traffic.

### 🟡 Intermediate

- **The IGW does 1:1 NAT (Network Address Translation).** Your instance only knows its private IP (`10.0.0.25`). The IGW swaps it with the public IP (`13.234.10.21`) on the way out, and back on the way in.
- **IGW vs NAT gateway:**
  - IGW = two-way door for resources **with** a public IP.
  - NAT gateway = outbound-only door for **private** resources. It sits in a public subnet and itself uses the IGW.
- **Elastic IP (EIP):** a static public IPv4 you own until you release it. A normal public IP changes when the instance stops and starts.
- **Public IPv4 is not free:** 💰 $0.005/hour per address (in use or idle). The IGW itself costs nothing.

### 🔴 Advanced

- **Egress-only Internet Gateway:** for IPv6 only. All IPv6 addresses are public, so this gives private IPv6 subnets outbound-only access (like NAT, but free per hour).
- **VPC Block Public Access:** an account- or Region-level switch that blocks IGW traffic for VPCs, with exclusions for subnets that really need it. Good guard rail for regulated accounts.
- **Ingress routing (gateway route table):** associate a route table with the IGW to send incoming traffic through a firewall (e.g. AWS Network Firewall) before it reaches the ALB.
- **You can't detach an IGW** while public IPs or EIPs in the VPC are still mapped. Release them first.

---

## 4. 🗺️ Architecture diagram: one customer request through the IGW

```mermaid
flowchart LR
  User["🛒 Customer in Pune"] -- "1. https://shopfast.com<br/>to 13.234.10.21" --> IGW
  subgraph VPC["shopfast-prod VPC 10.0.0.0/16"]
    IGW["Internet Gateway<br/>13.234.10.21 ⇄ 10.0.0.25"]
    subgraph PUB["public-a 10.0.0.0/24 · rt-public: 0.0.0.0/0 → igw"]
      ALB["ALB node<br/>10.0.0.25"]
      NAT["NAT gateway<br/>10.0.0.40 · EIP 65.0.88.12"]
    end
    subgraph APP["app-a 10.0.16.0/20 · rt-app-a: 0.0.0.0/0 → nat"]
      ECS["ECS task<br/>10.0.17.8"]
    end
  end
  IGW -- "2. NAT to 10.0.0.25" --> ALB
  ALB -- "3. forward" --> ECS
  ECS -- "4. payment API call" --> NAT
  NAT -- "5. out via IGW as 65.0.88.12" --> IGW
```

**The concrete example, step by step:**

| Step | What happens | Key used |
|---|---|---|
| 1 | Customer's browser sends a request to the ALB's public IP `13.234.10.21` | Public IP (key 3) |
| 2 | IGW swaps the public IP for the ALB's private IP `10.0.0.25` | IGW attached (key 1) |
| 3 | ALB's SG allows 443; ALB forwards to an ECS task | SG (key 4) |
| 4 | ECS task calls the payment API; its route table sends it to the NAT | Lesson 2.4 |
| 5 | NAT sends it out through the IGW using its own Elastic IP | Route to IGW (key 2) |

The ECS task never gets a public IP. **Only the ALB and the NAT touch the IGW.**

---

## 5. ⚖️ When to use / when NOT to use

| Need | Use | Not |
|---|---|---|
| Customers reach your website | IGW + ALB in public subnets | Public IPs on every app server |
| Private servers call out (payments, patches) | NAT gateway (which uses the IGW) | Moving servers to public subnets |
| Private IPv6 servers call out | Egress-only IGW (free hourly) | NAT gateway |
| Servers only talk to S3 / DynamoDB | Gateway endpoints, no internet at all | IGW or NAT |
| Admin access to servers | SSM Session Manager | SSH open to `0.0.0.0/0` via the IGW |
| A VPC that must never touch the internet | No IGW + VPC Block Public Access | "We'll just be careful" |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **VPC console → Internet gateways → Create internet gateway.** Name `shopfast-lab-igw`.
2. **Actions → Attach to VPC →** pick your lab VPC.
3. **Route tables →** your public route table **→ Edit routes → Add route** `0.0.0.0/0` → Internet Gateway. Save.
4. **Subnets →** public subnet **→ Edit subnet settings →** leave auto-assign off; you will give the server an Elastic IP or a public IP at launch.

### 6b. AWS CLI 🟡

Full script: [`code/cli/create-igw.sh`](code/cli/create-igw.sh).

```bash
export AWS_REGION=ap-south-1

# Create the IGW
IGW_ID=$(aws ec2 create-internet-gateway --query 'InternetGateway.InternetGatewayId' --output text)
echo $IGW_ID           # Expected: igw-0a1b2c3d4e5f67890

# Attach it to the VPC (key 1)
aws ec2 attach-internet-gateway --internet-gateway-id $IGW_ID --vpc-id $VPC_ID
# Expected: no output = success

# Check the attachment state
aws ec2 describe-internet-gateways --internet-gateway-ids $IGW_ID --query 'InternetGateways[0].Attachments' --output text
# Expected: available   vpc-0a1b2c3d4e5f67890

# Default route in the public route table (key 2)
aws ec2 create-route --route-table-id $RT_PUB --destination-cidr-block 0.0.0.0/0 --gateway-id $IGW_ID
# Expected: { "Return": true }

# Check all 4 keys for one instance
python3 code/cli/internet_check.py --instance-id i-0123456789abcdef0
# Expected: four lines with ✅ or ❌ and the reason
```

### 6c. Terraform 🔴

Folder: [`code/terraform/`](code/terraform/). The key part:

```hcl
resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id                 # create + attach in one resource
  tags   = { Name = "${var.name}-igw" }
}

resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

# Key 3: a public IP. Set false to reproduce the launch-day incident.
resource "aws_instance" "landing" {
  count                       = var.create_web_server ? 1 : 0
  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.public.id
  associate_public_ip_address = var.assign_public_ip
  vpc_security_group_ids      = [aws_security_group.web.id]
  # ...
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- Only the **ALB** and the **NAT gateways** sit behind the IGW. App and data tiers have no public IPs.
- AWS **WAF** (Web Application Firewall) on the ALB and **Shield** protect what comes through the gate.
- **VPC Block Public Access** is on for the data-analytics VPC that must never reach the internet.

### 📈 Scalability & HA
- The IGW is redundant across all AZs by design. You never scale it or put two in a VPC.
- High availability comes from the things behind it: ALB nodes and NATs in 3 AZs.

### 👀 Monitoring & alerts
- **VPC Flow Logs** on public subnets show who talks through the gate (lesson 2.7).
- **CloudTrail** + EventBridge alert on `AttachInternetGateway` and `CreateRoute` to `igw-` in VPCs that shouldn't have internet.
- **AWS Config** rule `ec2-instance-no-public-ip` flags instances with public IPs.

### 💰 Cost
- IGW: $0. Data out to the internet: ~$0.1093/GB in Mumbai (first 100 GB/month free across AWS).
- Public IPv4: $0.005/hour each. ShopFast audits idle EIPs monthly.
- Serving images via **CloudFront** is cheaper per GB than straight from the ALB through the IGW.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | Symptom | Fix |
|---|---|---|
| IGW created but not attached | `detached` state; nothing works | `attach-internet-gateway` |
| IGW attached, no route | Subnet is still private | Add `0.0.0.0/0 → igw` to its route table |
| No public IP on the instance | Times out from the internet | Elastic IP, or public IP at launch |
| SG allows 80 but site uses 443 | Connection refused / timeout | Open the right port (on the ALB, not the app) |
| Putting app servers in public subnets "to reach the internet" | Larger attack surface | Private subnet + NAT |
| Trying to delete an IGW with EIPs mapped | `DependencyViolation` error | Release EIPs, detach, then delete |

---

## 9. 🧪 Practice lab

Three exercises are in [labs.md](labs.md), with answers in [solutions.md](solutions.md). Each ends with a 🧹 cleanup.

---

## 10. 🎤 Interview & certification questions

1. **An EC2 instance in a subnet with an IGW route is unreachable. What do you check?** The 4 keys: IGW attached, route `0.0.0.0/0 → igw`, public IP/EIP, SG and NACL rules. The missing public IP is the most common cause.
2. **Can a VPC have two Internet Gateways for HA?** No. One IGW per VPC, and it is already highly available.
3. **Private instances need outbound IPv6 only. What do you use?** An egress-only Internet Gateway.
4. **Does traffic between a private EC2 and S3 need an IGW?** No. Use an S3 gateway endpoint; traffic stays on the AWS network.
5. **Why does the NAT gateway need an IGW?** The NAT gateway translates private IPs to its own EIP, but it still exits the VPC through the IGW.

---

## 11. 📝 Cheat sheet

Quick revision is in [cheatsheet.md](cheatsheet.md).

---

**Next:** [2.6 NAT Gateway](../06-nat-gateway/notes.md): how private servers get out to the internet without letting anyone in. After that, 2.7 Security groups, NACLs & Flow Logs.
