# 2.9.2 AWS Transit Gateway: ShopFast's central bus terminal

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [2.9.1 VPC peering](../01-vpc-peering/notes.md), [2.4 Route tables](../../04-route-tables/notes.md) |
| **Estimated cost** | 💰 **Not free.** In `ap-south-1`: **$0.07 per attachment per hour** (~$51/month each) + **$0.02 per GB** processed. The TGW itself has no hourly fee; attachments do. Lab 2: ~$0.21/hour for 3 VPC attachments. |
| **Learning outcomes** | Build a TGW hub, explain attachments, association and propagation, isolate prod from dev with TGW route tables, share a TGW across accounts, and estimate its cost |

> ⚠️ Code in this folder was checked offline only. It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> ShopFast moved 12 VPCs onto a new Transit Gateway on Friday. Everything "just worked" because the TGW used its **default route table**: every attachment associated with it and propagated into it.
> On Monday an intern's script in the **dev** VPC connected to the **prod orders database**. Nothing in the network stopped it.
> Fix: turn off default association/propagation and build **separate TGW route tables** for prod, non-prod and shared services.

---

## 2. 🧠 Simple analogy

The **central bus terminal** of the city.

| Bus terminal | Transit Gateway |
|---|---|
| Each society builds **one road** to the terminal | One **attachment** per VPC (or VPN, DX, peer TGW) |
| The terminal's **departure boards** | **TGW route tables** |
| Which board a society's buses read | **Association** (an attachment uses exactly one route table) |
| Which boards list a society as a destination | **Propagation** (an attachment can add its routes to many tables) |
| A "No entry" sign for a destination | **Blackhole route** |
| A terminal in another city linked by a highway | **TGW peering** (inter-Region) |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Transit Gateway (TGW):** a managed, highly available **regional router**. Connect each network to it **once**, and it routes between all of them. **Transitive** by design.
- **Hub and spoke:** 20 VPCs = **20 attachments**, not 190 peerings.
- **Attachment types:** VPC, Site-to-Site VPN, Direct Connect gateway, **TGW peering** (another Region or the same Region), Connect (GRE for SD-WAN appliances), and AWS Cloud WAN.
- You still need **VPC route tables** pointing at the TGW (`10.0.0.0/8 → tgw-…`). The TGW has its **own** route tables too. Two layers of routing.

### 🟡 Intermediate

- **VPC attachment subnets:** pick **one subnet per AZ**. The TGW puts an ENI there. Use small dedicated `/28` "tgw" subnets. Traffic can only enter/leave the VPC through AZs that have an attachment subnet.
- **Association:** each attachment is linked to **exactly one** TGW route table. That table decides where its traffic goes.
- **Propagation:** an attachment can **advertise its CIDRs** into one or more TGW route tables automatically (VPC CIDRs, BGP routes from VPN/DX).
- **Static routes and blackholes:** add routes by hand (for example `0.0.0.0/0 → egress VPC`) or **drop** a range on purpose (`10.2.0.0/16 → blackhole`).
- **Segmentation recipe (ShopFast):**

| TGW route table | Associated attachments | Propagations into it | Result |
|---|---|---|---|
| `rt-prod` | prod, payments | prod, payments, shared, warehouse VPN/DX | Prod reaches prod + shared + on-prem |
| `rt-nonprod` | staging, dev | staging, dev, shared | Dev never learns prod routes |
| `rt-shared` | shared-services | everything | Shared services (CI runners, endpoints, DNS) reach all |
| `rt-onprem` | VPN, DX gateway | prod, shared | Warehouse reaches prod and shared only |

- **Cross-account:** share the TGW with other accounts through **AWS RAM** (Resource Access Manager), usually from a central **network account** in AWS Organizations. Turn on **auto-accept shared attachments** only if you trust every account.

### 🔴 Advanced

- **Bandwidth:** up to **100 Gbps per VPC attachment per AZ** (each direction). VPN attachments use **ECMP** (equal-cost multi-path) across tunnels to go beyond one tunnel's limit (needs BGP).
- **MTU:** 8500 bytes between VPCs, DX and peering; **1500 for VPN**.
- **Appliance mode:** for a central **inspection VPC** (AWS Network Firewall, third-party firewalls), turn appliance mode on for that attachment so both directions of a flow use the **same AZ** (stateful firewalls need symmetry).
- **Central egress:** one egress VPC with NAT gateways, `0.0.0.0/0 → egress attachment` in spoke TGW tables. Saves NAT hours but adds $0.02/GB. Do the math.
- **TGW peering:** connects TGWs across Regions (Mumbai ↔ Singapore DR). **Static routes only**, traffic encrypted on the AWS backbone.
- **Security group referencing** across a TGW is supported for VPCs in the same Region (turn it on for the TGW and the attachment). Not across TGW peering.
- **Quotas (defaults):** 5 TGWs per account, 5,000 attachments per TGW, 20 TGW route tables, 10,000 routes total, 50 peering attachments.
- **TGW vs Cloud WAN:** Cloud WAN is a global, policy-driven network built on TGW-like edges. Consider it when you run many Regions and want one policy document.

---

## 4. 🗺️ Architecture diagram

```mermaid
flowchart TB
  subgraph TGW["Transit Gateway shopfast-tgw (ap-south-1)<br/>default association + propagation OFF"]
    RTP["rt-prod"]
    RTN["rt-nonprod"]
    RTS["rt-shared"]
    RTO["rt-onprem"]
  end
  PROD["prod 10.0.0.0/16"] -- associate --> RTP
  PAY["payments 10.3.0.0/16"] -- associate --> RTP
  STG["staging 10.1.0.0/16"] -- associate --> RTN
  DEV["dev 10.2.0.0/16"] -- associate --> RTN
  SHR["shared 10.100.0.0/16"] -- associate --> RTS
  DXVPN["warehouse DX + VPN<br/>172.20.0.0/16"] -- associate --> RTO
  RTP -. "routes to prod, payments, shared, warehouse" .- PROD
  RTN -. "routes to staging, dev, shared only" .- DEV
```

```
 VPC side (prod app route table)           TGW side (rt-prod)
 10.0.0.0/16    local                      10.0.0.0/16    → att-prod      (propagated)
 10.0.0.0/8     tgw-0abc (everything 10.x) 10.3.0.0/16    → att-payments  (propagated)
 172.20.0.0/16  tgw-0abc (warehouse)       10.100.0.0/16  → att-shared    (propagated)
 0.0.0.0/0      nat-... (own NAT)          172.20.0.0/16  → att-dxgw      (propagated, BGP)
                                           10.1.0.0/16    blackhole       (static, belt and braces)
```

---

## 5. ⚖️ When to use / when NOT to use

| Situation | Best choice | Why |
|---|---|---|
| 10+ VPCs, many accounts | **Transit Gateway** | One attachment each, central routing, RAM sharing |
| Need prod / non-prod isolation on a shared network | **TGW route tables** | Association + propagation control who learns what |
| Many VPCs + VPN + DX to on-prem | **TGW** | One VPN/DX attachment serves every VPC (peering can't do this) |
| 2–3 VPCs, heavy traffic, tight budget | **VPC peering** | No hourly or per-GB processing fee |
| One service shared with many consumers, overlapping CIDRs | **PrivateLink** | Works with overlap, one-way service access |
| Many Regions, policy-driven global network | **AWS Cloud WAN** | Global network with segments from one policy |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **VPC → Transit gateways → Create.** Name `shopfast-tgw`, ASN `64512`, **untick** "Default route table association" and "Default route table propagation", DNS support on.
2. **Transit gateway attachments → Create** one VPC attachment per VPC, choosing the `/28` tgw subnet in each AZ.
3. **Transit gateway route tables → Create** `rt-prod`, `rt-nonprod`, `rt-shared`. Add **associations** and **propagations** as in the table above.
4. In each VPC route table, add `10.0.0.0/8 → tgw-…`.

### 6b. AWS CLI 🟡

```bash
# Create the TGW with default association/propagation OFF (forces explicit segmentation)
aws ec2 create-transit-gateway --description "ShopFast hub" \
  --options AmazonSideAsn=64512,DefaultRouteTableAssociation=disable,DefaultRouteTablePropagation=disable,DnsSupport=enable \
  --tag-specifications 'ResourceType=transit-gateway,Tags=[{Key=Name,Value=shopfast-tgw},{Key=Project,Value=shopfast}]' \
  --query 'TransitGateway.TransitGatewayId' --output text
# Expected: tgw-0a1b2c3d4e5f67890   (state "pending" for ~2-5 minutes, then "available")

# Attach the prod VPC through its two /28 tgw subnets (💰 $0.07/hour from now on)
aws ec2 create-transit-gateway-vpc-attachment --transit-gateway-id tgw-0a1b2c3d4e5f67890 \
  --vpc-id vpc-0prod1111aaaa --subnet-ids subnet-0tgwa111 subnet-0tgwb222 \
  --query 'TransitGatewayVpcAttachment.TransitGatewayAttachmentId' --output text
# Expected: tgw-attach-0prod0000000001

# Create a route table, associate prod with it, and propagate prod + shared into it
aws ec2 create-transit-gateway-route-table --transit-gateway-id tgw-0a1b2c3d4e5f67890 \
  --query 'TransitGatewayRouteTable.TransitGatewayRouteTableId' --output text
# Expected: tgw-rtb-0prod000000000001
aws ec2 associate-transit-gateway-route-table --transit-gateway-route-table-id tgw-rtb-0prod000000000001 \
  --transit-gateway-attachment-id tgw-attach-0prod0000000001 --query 'Association.State' --output text
# Expected: associating
aws ec2 enable-transit-gateway-route-table-propagation --transit-gateway-route-table-id tgw-rtb-0prod000000000001 \
  --transit-gateway-attachment-id tgw-attach-0shared000000001 --query 'Propagation.State' --output text
# Expected: enabling

# Read what rt-prod has learned
aws ec2 search-transit-gateway-routes --transit-gateway-route-table-id tgw-rtb-0prod000000000001 \
  --filters Name=state,Values=active,blackhole \
  --query 'Routes[].[DestinationCidrBlock,Type,State]' --output text
# Expected: 10.0.0.0/16 propagated active
#           10.100.0.0/16 propagated active

# Point the VPC side at the TGW
aws ec2 create-route --route-table-id rtb-0prodapp1111 --destination-cidr-block 10.0.0.0/8 \
  --transit-gateway-id tgw-0a1b2c3d4e5f67890
# Expected: { "Return": true }
```

Full scripts: [code/cli/create-tgw-lab.sh](code/cli/create-tgw-lab.sh), [code/cli/cleanup.sh](code/cli/cleanup.sh), cost helper [code/cli/tgw_cost.py](code/cli/tgw_cost.py).

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) builds prod, dev and shared VPCs, a TGW with defaults off, `rt-prod` / `rt-nonprod` / `rt-shared`, associations, propagations, a blackhole for prod in `rt-nonprod`, VPC routes, free test ENIs and CloudWatch alarms on dropped packets.

```hcl
resource "aws_ec2_transit_gateway" "hub" {
  description                     = "ShopFast hub"
  amazon_side_asn                 = 64512
  default_route_table_association = "disable" # no accidental "everyone talks to everyone"
  default_route_table_propagation = "disable"
  dns_support                     = "enable"
  tags                            = { Name = "${var.project}-tgw" }
}

resource "aws_ec2_transit_gateway_route_table_propagation" "this" {
  for_each                       = local.propagations # e.g. "nonprod:shared"
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.this[each.value.vpc].id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.this[each.value.rt].id
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- TGW lives in a dedicated **network account**, shared with workload accounts via **RAM**. Auto-accept **off**; attachments are approved by the network team (or by automation with checks).
- **Segment** with route tables; add **blackhole** routes for ranges that must never be reached.
- Central **inspection VPC** with AWS Network Firewall for east-west traffic between prod and shared, with **appliance mode** on.
- SCP (Service Control Policy) denies `ec2:CreateTransitGatewayRoute*` outside the network account.

### 📈 Scalability & HA
- TGW is multi-AZ by design. Give every attachment a subnet in **every AZ** that runs workloads, or that AZ loses connectivity.
- Up to 100 Gbps per VPC attachment per AZ. For DR, **TGW peering** Mumbai ↔ Singapore with static routes.

### 👀 Monitoring & alerts
- CloudWatch metrics per TGW and attachment: `BytesIn`, `BytesOut`, `PacketDropCountNoRoute`, `PacketDropCountBlackhole`.
- **TGW Flow Logs** to S3 for who-talks-to-whom; **Network Manager** for a topology view and route analysis.
- Alarm: `PacketDropCountNoRoute > 0` for 5 minutes on prod attachments = a route is missing.

### 💰 Cost (ap-south-1, approx.)

| Item | Count | Monthly |
|---|---|---|
| VPC attachments | 20 × $0.07 × 730 h | ~$1,022 |
| VPN + DX gateway attachments | 2 × $0.07 × 730 h | ~$102 |
| Data processed | 30 TB × $0.02 | ~$600 |
| **Total** | | **~$1,724/month** |

Savings ideas: keep a heavy two-VPC flow on **peering**; don't attach dev VPCs that never need to talk to anything; delete lab attachments the same day. Try [code/cli/tgw_cost.py](code/cli/tgw_cost.py).

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Default association/propagation left ON | Every VPC can reach every other VPC (dev → prod) | Disable defaults, use explicit route tables |
| VPC route table not updated | TGW has routes, VPC sends traffic to NAT/IGW instead | Add `10.0.0.0/8 → tgw` in each VPC table |
| Attachment subnet in only one AZ | Instances in the other AZs can't use the TGW | One attachment subnet per AZ |
| Firewall VPC without appliance mode | Asymmetric flows dropped by stateful firewall | Enable appliance mode on the inspection attachment |
| Expecting dynamic routes over TGW peering | Routes don't appear in the other Region | Add static routes for peering attachments |
| Overlapping CIDRs attached | Only one wins; the other is unreachable | Unique CIDRs (2.1), or NAT/PrivateLink |
| Forgotten lab attachments | ~$51/month each | Run cleanup; budget alert |

---

## 9. 🧪 Practice lab

[Lab 2 (Medium)](../labs.md#-lab-2-medium-transit-gateway-hub-with-prod--dev-isolation) builds a TGW hub with prod, dev and shared VPCs, then proves with Reachability Analyzer that dev can reach shared but **not** prod. 💰 ~$0.21/hour. Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **A company has 40 VPCs in 6 accounts and a VPN to its office. Every VPC must reach the office; dev must not reach prod. Design?** One TGW in a network account shared via RAM. VPN attached once. Separate TGW route tables for prod and non-prod; both get the VPN routes; neither propagates into the other.
2. **After attaching VPCs to a TGW, instances still can't talk. TGW route tables look correct. What is missing?** The **VPC** route tables need routes to the TGW (and SGs must allow the traffic).
3. **Traffic through a central firewall VPC works one way only. Why?** Appliance mode is off; return traffic went to a firewall in another AZ. Turn on appliance mode.
4. **How do you connect a Mumbai TGW to a Singapore TGW?** TGW peering attachment, accepted in Singapore, with **static** routes on both sides.
5. **Peering or TGW for 2 VPCs exchanging 100 TB/month?** Peering. TGW would add ~$2,000/month in processing fees with no benefit.

---

## 11. 📝 Cheat sheet

- Attachment ($0.07/h Mumbai) + $0.02/GB. 1 association, many propagations per attachment.
- Defaults OFF in prod. Two routing layers: VPC table → TGW, TGW table → attachment.
- 100 Gbps per VPC attachment per AZ · MTU 8500 (VPN 1500) · peering = static routes · RAM to share.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [2.9.3 Site-to-Site VPN](../03-site-to-site-vpn/notes.md): bring the Bhiwandi warehouse onto this hub.
