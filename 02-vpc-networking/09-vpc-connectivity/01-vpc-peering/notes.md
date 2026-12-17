# 2.9.1 VPC Peering: a private footbridge between two ShopFast VPCs

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [2.1 VPC CIDR](../../01-vpc-cidr/notes.md) (overlap), [2.4 Route tables](../../04-route-tables/notes.md) (longest prefix match) |
| **Estimated cost** | Peering itself: **free** (no hourly charge). Data inside one AZ: free. Data across AZs: ~$0.01/GB **each way**. Inter-Region: normal inter-Region transfer rates. Lab: optional Reachability Analyzer runs at $0.10 each. |
| **Learning outcomes** | Create and accept a peering, add routes on **both** sides, explain non-transitive routing, spot the overlapping-CIDR trap, and know when peering beats Transit Gateway |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `bash -n`, `py_compile`). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> ShopFast peered **payments** (10.3.0.0/16) to **shared-services** (10.100.0.0/16), and shared-services was already peered to **prod** (10.0.0.0/16).
> Payments tried to call the orders API in prod through shared-services. Every request timed out. Someone added a route `10.0.0.0/16 → pcx-shared` in payments. Still nothing.
> Peering does not forward traffic for a third VPC. Ever. They needed a direct peering (or a Transit Gateway).

---

## 2. 🧠 Simple analogy

Two gated societies build a **private footbridge** between them.

| Footbridge | VPC peering |
|---|---|
| Society A asks, society B agrees | **Requester** VPC sends a request, **accepter** VPC accepts |
| Signboards in both societies saying "Society B → footbridge" | A **route in both VPCs'** route tables (target `pcx-…`) |
| Door guards still check every visitor | **Security groups and NACLs** still apply |
| You can't walk from A, across B, to a footbridge on B's other side | **Not transitive** |
| You can't use B's main gate to go out to the city | **No edge-to-edge routing** (no peer's IGW, NAT, VPN or DX) |
| Two societies with the same flat numbers can't share postmen | **Overlapping CIDRs are not allowed** |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **VPC peering connection (`pcx-…`):** a private network link between **exactly two** VPCs. Instances talk using **private IPs**, as if in one network.
- Traffic stays on the **AWS backbone**. It never touches the internet. There is **no gateway box**, so no single point of failure and no bandwidth cap beyond the instances themselves.
- Works **same account or cross-account**, **same Region or inter-Region**.
- Three steps, every time: **request → accept → route (both sides)**. Then open the security groups.

### 🟡 Intermediate

- **Routes on both sides.** VPC A needs `10.100.0.0/16 → pcx-123`. VPC B needs `10.0.0.0/16 → pcx-123`. Forget one side and replies are lost.
- You can route **part** of a peer (one /24) instead of the whole /16. Longest prefix match picks the most specific route (lesson 2.4).
- **Non-transitive:** A↔B and B↔C does **not** give A↔C. You need A↔C directly.
- **No edge-to-edge routing:** a VPC can't use its peer's Internet Gateway, NAT gateway, Site-to-Site VPN, Direct Connect, or **gateway endpoint** (S3/DynamoDB). Interface endpoints **can** be reached (they are just private IPs).
- **Overlapping CIDRs:** you can't create a peering if **any** IPv4 CIDR of the two VPCs overlaps (primary or secondary). This is why lesson 2.1 planned unique ranges per VPC.
- **Security group referencing:** in the **same Region**, a SG rule can name the peer's SG (`sg-…` from another account written as `account-id/sg-id`). Not across Regions: use CIDRs there.
- **DNS:** turn on "allow DNS resolution from the peer" so the peer's public DNS names (like an RDS endpoint) resolve to **private** IPs.

### 🔴 Advanced

- **Full mesh math:** n VPCs need **n × (n − 1) / 2** peerings. 5 VPCs = 10. 20 VPCs = **190**, each with routes on both sides. That is when Transit Gateway wins.
- **Quotas:** 50 active peerings per VPC by default (adjustable up to 125). Only **one** peering between the same two VPCs. Routes count toward the route table limit (50 by default).
- **Inter-Region peering:** encrypted, MTU 1500 (same-Region peering supports 9001 jumbo frames), no SG referencing, IPv6 supported.
- **Cost edge:** peering has **no per-GB processing fee**. TGW charges $0.02/GB on top. For a heavy, stable flow between two VPCs (for example 50 TB/month of analytics), peering is much cheaper.
- **Same-AZ data is free.** "Same AZ" means the same **AZ ID** (`aps1-az1`), not the same AZ name (names are shuffled per account).

---

## 4. 🗺️ Architecture diagram

### 4a. The non-transitive trap

```mermaid
flowchart LR
  PAY["payments VPC<br/>10.3.0.0/16"] -- "pcx-pay-shr ✅" --- SHR["shared-services VPC<br/>10.100.0.0/16"]
  SHR -- "pcx-shr-prod ✅" --- PROD["prod VPC<br/>10.0.0.0/16"]
  PAY -. "❌ no transit through shared-services" .-> PROD
```

### 4b. ShopFast production use: one heavy, simple link

```
 prod VPC 10.0.0.0/16                       analytics VPC 10.4.0.0/16
 ┌──────────────────────────┐   pcx-prod-ana   ┌──────────────────────────┐
 │ app subnets 10.0.16.0/20 │ ◄──────────────► │ EMR / Spark 10.4.16.0/20 │
 │ rt-app: 10.4.0.0/16→pcx  │  (50 TB/month,   │ rt-ana: 10.0.0.0/16→pcx  │
 │ SG orders-db: 5432 from  │   no per-GB fee) │                          │
 │   sg-spark (referenced)  │                  │                          │
 └──────────────────────────┘                  └──────────────────────────┘
 Everything else (20 VPCs, warehouse, DR) goes through the Transit Gateway (2.9.2).
```

---

## 5. ⚖️ When to use / when NOT to use

| Use VPC peering when… | Use something else when… |
|---|---|
| 2–5 VPCs, simple and stable | 10+ VPCs, or you need transit → **Transit Gateway** |
| A heavy flow between two VPCs where TGW's $0.02/GB hurts | You need central inspection (firewall) between VPCs → **TGW + Network Firewall** |
| Low latency, no extra hop, no bandwidth cap | CIDRs **overlap** → re-IP, or expose one service with **PrivateLink** (2.8) |
| Cross-account sharing of one service network | Only one service is shared, to many consumers → **PrivateLink** |
| You want zero hourly cost | On-prem must reach the VPC through the peer → not possible (no edge-to-edge) |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **VPC → Peering connections → Create.** Requester = `shopfast-prod`, accepter = `shopfast-shared` (same account, `ap-south-1`).
2. Select it → **Actions → Accept request** (in the accepter account if cross-account).
3. **Route tables:** in prod app tables add `10.100.0.0/16 → pcx-…`; in shared tables add `10.0.0.0/16 → pcx-…`.
4. **Security groups:** allow the port from the peer CIDR or peer SG.
5. Optional: **Actions → Edit DNS settings → Allow accepter VPC to resolve DNS of requester hosts to private IP**.

### 6b. AWS CLI 🟡

```bash
# Request a peering from prod to shared-services (same account, same Region)
aws ec2 create-vpc-peering-connection --vpc-id vpc-0prod1111aaaa --peer-vpc-id vpc-0shared2222bbbb \
  --tag-specifications 'ResourceType=vpc-peering-connection,Tags=[{Key=Name,Value=pcx-prod-shared},{Key=Project,Value=shopfast}]' \
  --query 'VpcPeeringConnection.VpcPeeringConnectionId' --output text
# Expected: pcx-0a1b2c3d4e5f67890

# Accept it (run in the accepter account/Region)
aws ec2 accept-vpc-peering-connection --vpc-peering-connection-id pcx-0a1b2c3d4e5f67890 \
  --query 'VpcPeeringConnection.Status.Code' --output text
# Expected: provisioning   (becomes "active" a few seconds later)

# Route from prod to shared-services ...
aws ec2 create-route --route-table-id rtb-0prodapp1111 --destination-cidr-block 10.100.0.0/16 \
  --vpc-peering-connection-id pcx-0a1b2c3d4e5f67890
# Expected: { "Return": true }

# ... and the return route from shared-services to prod (the step people forget)
aws ec2 create-route --route-table-id rtb-0sharedapp2222 --destination-cidr-block 10.0.0.0/16 \
  --vpc-peering-connection-id pcx-0a1b2c3d4e5f67890
# Expected: { "Return": true }

# Try to peer with the acquired company QuickCart (10.0.0.0/16, same as prod)
aws ec2 create-vpc-peering-connection --vpc-id vpc-0prod1111aaaa --peer-vpc-id vpc-0quickcart3333
# Expected: the request ends in status "failed" with message "overlapping CIDRs" (check with describe-vpc-peering-connections)
```

Full scripts: [code/cli/create-peering-lab.sh](code/cli/create-peering-lab.sh), [code/cli/cleanup.sh](code/cli/cleanup.sh), audit with [code/cli/peering_audit.py](code/cli/peering_audit.py).

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) builds three free VPCs (prod, shared-services, payments), peers prod↔shared and shared↔payments, adds routes on both sides, and creates one free ENI per VPC so Reachability Analyzer can prove the non-transitive rule.

```hcl
resource "aws_vpc_peering_connection" "this" {
  for_each    = var.peerings                       # e.g. { prod-shared = { a = "prod", b = "shared" } }
  vpc_id      = aws_vpc.this[each.value.a].id      # requester
  peer_vpc_id = aws_vpc.this[each.value.b].id      # accepter (same account + Region → auto_accept works)
  auto_accept = true
  tags        = { Name = "pcx-${each.key}" }
}

# Routes on BOTH sides: one resource per direction
resource "aws_route" "a_to_b" {
  for_each                  = var.peerings
  route_table_id            = aws_route_table.this[each.value.a].id
  destination_cidr_block    = var.vpcs[each.value.b].cidr
  vpc_peering_connection_id = aws_vpc_peering_connection.this[each.key].id
}
```

---

## 7. 🏭 In production (ShopFast)

ShopFast keeps peering for **one** job: prod ↔ analytics (50 TB/month). Everything else uses the Transit Gateway.

### 🔐 Security
- Route **only the subnets that need it** (for example `10.4.16.0/20`, not the whole /16).
- Use **SG referencing** (`sg-spark` may reach `orders-db:5432`), not wide CIDR rules.
- Cross-account peering: the accepter account reviews every request. Tag owner and purpose.
- Remember NACLs (stateless): allow the return ephemeral ports.

### 📈 Scalability & HA
- No gateway to scale or fail. Bandwidth follows the instances.
- Watch the **routes per table** and **peerings per VPC** quotas as you grow. Past ~5 VPCs, move to TGW.

### 👀 Monitoring & alerts
- **VPC Flow Logs** on both sides (`REJECT` on the peer CIDR = SG/NACL problem; no record at all = route problem).
- **Reachability Analyzer** ($0.10 per run) explains *which* hop blocks a path.
- EventBridge rule on `CreateVpcPeeringConnection` / `AcceptVpcPeeringConnection` (CloudTrail) → SNS to the network team.

### 💰 Cost
| Flow | Monthly data | Peering | Transit Gateway |
|---|---|---|---|
| prod ↔ analytics, cross-AZ | 50 TB | 50,000 GB × $0.01 × 2 ≈ **$1,000** (same-AZ placement: $0) | 2 × $0.07 × 730 + 50,000 × $0.02 ≈ **$1,100** + cross-AZ |

Rule of thumb: few VPCs + heavy traffic → peering. Many VPCs → TGW; its management savings beat the per-GB fee.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Route added on one side only | Requests leave, replies never return (timeouts) | Route in **both** VPCs |
| Expecting A→B→C transit | Timeouts to C | Peer A↔C, or use TGW |
| Planning to share one NAT / IGW / VPN through a peer | Not supported (no edge-to-edge routing) | NAT per VPC, or TGW with a central egress VPC |
| Expecting the peer's **S3 gateway endpoint** to work | S3 calls go to NAT or fail | Gateway endpoint in every VPC (it's free) |
| Overlapping CIDRs (acquisitions, default 172.31.0.0/16 VPCs) | Peering request fails | Plan unique CIDRs (2.1); for overlap use PrivateLink or re-IP |
| SG referencing across Regions | Rule can't be created | Use CIDR rules for inter-Region peers |
| Peering request left "pending-acceptance" | Expires after 7 days | Accept in the accepter account, or `auto_accept` in Terraform (same account only) |

---

## 9. 🧪 Practice lab

[Lab 1 (Easy)](../labs.md#-lab-1-easy-vpc-peering-and-the-non-transitive-rule) builds prod ↔ shared ↔ payments and proves, with Reachability Analyzer, that payments can't reach prod through shared-services. Answers in [solutions.md](../solutions.md).

Quick paper exercise: ShopFast has 8 VPCs. How many peerings for a full mesh? How many route entries in total (one route per direction)? *(Answer: 28 peerings, 56 routes.)*

---

## 10. 🎤 Interview & certification questions

1. **VPC A peers with B, B peers with C. Can A reach C?** No. Peering is non-transitive. Peer A↔C or use Transit Gateway.
2. **Two VPCs are 10.0.0.0/16 and 10.0.128.0/17. Can you peer them?** No. The ranges overlap. Re-IP one VPC, or expose the needed service with PrivateLink.
3. **Peering is active, routes exist on both sides, but pings fail. What next?** Security groups (allow ICMP/port from the peer CIDR or SG), NACLs (return ephemeral ports), and the OS firewall. Flow Logs show `REJECT`.
4. **Can VPC B reach the internet through VPC A's NAT gateway over peering?** No. No edge-to-edge routing. Use a NAT per VPC, or a central egress VPC behind a Transit Gateway.
5. **Cheapest way to move 50 TB/month between two VPCs in the same Region?** VPC peering (no hourly fee, no processing fee), ideally with the busy workloads in the same AZ ID.

---

## 11. 📝 Cheat sheet

- `create-vpc-peering-connection` → `accept-vpc-peering-connection` → `create-route` ×2 → SG rules.
- Non-transitive · no overlap · no edge-to-edge · one pcx per VPC pair · 50 (→125) per VPC.
- Same-Region: SG referencing + jumbo frames. Inter-Region: encrypted, no SG referencing, MTU 1500.
- Cost: no hourly fee; same AZ ID free; cross-AZ $0.01/GB each way.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [2.9.2 Transit Gateway](../02-transit-gateway/notes.md): one hub instead of 190 footbridges.
