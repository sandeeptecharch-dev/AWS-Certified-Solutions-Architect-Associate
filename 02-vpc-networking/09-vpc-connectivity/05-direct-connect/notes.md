# 2.9.5 AWS Direct Connect: ShopFast's private expressway to AWS

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [2.9.2 Transit Gateway](../02-transit-gateway/notes.md), [2.9.3 Site-to-Site VPN](../03-site-to-site-vpn/notes.md); BGP basics from 2.9.3 |
| **Estimated cost** | 💰 **Expensive and slow to set up.** `ap-south-1` examples: **1 Gbps dedicated port $0.30/hour** (~$219/month), **10 Gbps $2.25/hour** (~$1,643/month), hosted 1 Gbps ~$0.33/hour. **Plus** data transfer out ~$0.045–0.16 per GB (depends on the DX location). Data in is free. Plus your telecom circuit and colocation cross-connect fees. |
| **Learning outcomes** | Explain dedicated vs hosted connections, DX locations, private/transit/public VIFs, the DX gateway, the resilience models, encryption options, and why a VPN backup is standard |

> ⚠️ Direct Connect needs a physical circuit, so it **cannot be run in a lab**. This concept uses diagrams, a cost calculator ([code/cli/hybrid_cost.py](code/cli/hybrid_cost.py)) and a paper design. The Terraform in [code/terraform/](code/terraform/) is **reference code**: it passed `terraform validate` but was never applied (it needs a real `dxcon-…` connection ID).

---

## 1. 🎯 Why this matters

> ShopFast's warehouse moved to **one 1 Gbps Direct Connect** link. It was fast and steady for a year.
> Then road work near the colocation building **cut the fibre**. The backup VPN existed on paper only. Stock sync and label printing were down for **9 hours** during a sale.
> Direct Connect is a **single physical cable** unless you buy more. Production needs **two locations** (or at least DX + VPN backup).

---

## 2. 🧠 Simple analogy

ShopFast builds a **private expressway** from its warehouse to the society.

| Private expressway | Direct Connect |
|---|---|
| The toll plaza where your road joins the AWS highway | **DX location** (a colocation data centre, e.g. one in Mumbai) |
| Building your own lane vs renting a lane from a transport company | **Dedicated** connection vs **hosted** connection (via a DX Partner) |
| Lanes painted for different destinations | **Virtual interfaces (VIFs)**: private, transit, public |
| A flyover junction that reaches societies in any city | **Direct Connect gateway** (global) |
| A second expressway on a different route | **Second DX location** (resilience) |
| The public highway with an armoured van, if both expressways close | **Site-to-Site VPN backup** |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **AWS Direct Connect (DX):** a **private, dedicated network connection** from your data centre/office to AWS. It does **not** use the internet.
- **Why:** steady bandwidth, lower and predictable latency, lower data-out price than internet, and large transfers (backups, analytics, migration).
- **But:** takes **weeks to months** (telecom circuit, cross-connect), costs more fixed money, and is **not encrypted by default**.

### 🟡 Intermediate

- **Connection types:**

| | Dedicated | Hosted |
|---|---|---|
| Who provisions | AWS gives you a port at the DX location | A **DX Partner** (telecom) provisions it for you |
| Speeds | 1, 10, 100 Gbps (400 Gbps at some locations) | 50 Mbps up to 25 Gbps (partner dependent) |
| VIFs | Up to 50 private/public + transit VIFs | **One VIF** per hosted connection |
| Good for | Large, steady traffic | Smaller sites, faster start, partner-managed |

- **Virtual interfaces (VIFs):** a VLAN + BGP session on the connection.
  - **Private VIF:** to a **VGW** (one VPC) or a **DX gateway** → VGWs.
  - **Transit VIF:** to a **DX gateway → Transit Gateway** (many VPCs). **ShopFast uses this.**
  - **Public VIF:** to **AWS public endpoints** (S3, DynamoDB public IPs) over DX, not the internet.
- **DX gateway (DXGW):** a **global** object. One DX in Mumbai can reach TGWs/VGWs in Mumbai **and** Singapore. It does not route between VPCs or between your sites (except with SiteLink).
- **BGP** carries routes both ways. Limit what you advertise with **allowed prefixes** on the DXGW association.

### 🔴 Advanced

- **Resilience models** (AWS Direct Connect Resiliency Toolkit):

| Model | Design | Survives | SLA |
|---|---|---|---|
| **Maximum resiliency** | 2 connections at **each of 2** DX locations (4 total) | Device, connection and whole-location failure | 99.99% |
| **High resiliency** | 1 connection at **each of 2** DX locations | Location failure | 99.9% |
| **Development & test** | 2 connections at 1 location | Device failure only | none |
| **DX + VPN backup** | 1 DX + S2S VPN on the same TGW | Fibre/location cut, at internet speed | — |

- **LAG (Link Aggregation Group):** bundle up to 4 same-speed connections at one location into one logical link (more bandwidth, not location resilience).
- **Encryption:**
  - **MACsec** (layer 2) on dedicated 10/100/400 Gbps connections, at line rate.
  - **IPsec VPN over DX**: Private IP VPN on a transit VIF to the TGW. Encrypts everything, limited by tunnel speed.
- **Route preference:** for the same prefix, AWS prefers **DX-learned routes over VPN**. Longest prefix still wins first. Use BGP AS-path prepending / local preference to control active/standby across DX links.
- **SiteLink:** send traffic between your own sites through DX locations, without going through a Region.
- **Pricing model:** **port-hours** (from the first hour the connection is up, or 90 days after order, whichever comes first) + **data transfer out** per GB. Data in is free.
- **Ordering steps:** request → download **LOA-CFA** (Letter of Authorization) → telecom/colocation creates the **cross-connect** → connection "available" → create VIFs → BGP up.

---

## 4. 🗺️ Architecture diagram

```mermaid
flowchart LR
  subgraph WH["Bhiwandi warehouse 172.20.0.0/16"]
    RA["Router A"]
    RB["Router B"]
  end
  subgraph L1["DX location 1 (Mumbai)"]
    D1["1 Gbps dedicated<br/>dxcon-a"]
  end
  subgraph L2["DX location 2 (Mumbai, different building)"]
    D2["1 Gbps dedicated<br/>dxcon-b"]
  end
  DXGW{{"Direct Connect gateway<br/>(global) ASN 64513"}}
  subgraph AWS["AWS"]
    TGW(("TGW Mumbai<br/>shopfast-tgw"))
    TGWS(("TGW Singapore<br/>DR"))
  end
  RA == "telecom circuit" ==> D1
  RB == "telecom circuit" ==> D2
  D1 -- "transit VIF (BGP)" --> DXGW
  D2 -- "transit VIF (BGP)" --> DXGW
  DXGW --> TGW
  DXGW --> TGWS
  RA -. "S2S VPN backup over internet" .-> TGW
```

High resiliency: 2 locations. If both DX links fail, BGP moves traffic to the VPN backup automatically (DX routes are preferred while they exist).

---

## 5. ⚖️ When to use / when NOT to use

| Situation | Best choice | Why |
|---|---|---|
| Steady 1–100 Gbps between DC and AWS | **Direct Connect** | Private fibre, predictable |
| Moving 500 TB once, next month | **Snowball** (or DataSync over existing links) | DX takes weeks to arrive |
| Need connectivity **this week** | **S2S VPN** now, DX later | VPN is live in minutes |
| Regulated data must not cross the internet, and must be encrypted | **DX + MACsec** or **VPN over DX** | DX alone is not encrypted |
| Small branch, 100 Mbps | **Hosted DX** via partner, or S2S VPN | Cheaper fixed cost |
| Budget-critical, low traffic | **S2S VPN** | DX port + circuit fees dominate |

---

## 6. 💻 Hands-on

> These commands are **for reading and understanding**. Creating a connection starts a physical order and billing. Don't run `create-connection` in a lab account.

### 6a. Console (short) 🟢

1. **Direct Connect → Connections → Create** (or use the **Resiliency Toolkit** wizard): pick "High resiliency", two Mumbai locations, 1 Gbps.
2. Download the **LOA-CFA** and send it to your telecom/colocation provider for the cross-connect.
3. **Direct Connect gateways → Create** `shopfast-dxgw`, ASN 64513. **Associate** it with `shopfast-tgw`, allowed prefixes `10.0.0.0/14`, `10.100.0.0/16`.
4. On each connection: **Create virtual interface → Transit**, VLAN, your BGP ASN 65020, DXGW `shopfast-dxgw`.
5. Configure BGP on your routers; check the VIF state becomes **available** and BGP **up**.

### 6b. AWS CLI 🟡

```bash
# Which DX locations exist in Mumbai? (free, read-only)
aws directconnect describe-locations --region ap-south-1 \
  --query 'locations[].[locationCode,locationName]' --output text
# Expected: a list of Mumbai colocation sites (codes and names vary)

# Create a global DX gateway (no hourly charge by itself)
aws directconnect create-direct-connect-gateway --direct-connect-gateway-name shopfast-dxgw \
  --amazon-side-asn 64513 --query 'directConnectGateway.directConnectGatewayId' --output text
# Expected: 5f8e1234-abcd-4ef0-9876-0123456789ab

# Associate it with the Transit Gateway and limit what AWS advertises to the warehouse
aws directconnect create-direct-connect-gateway-association \
  --direct-connect-gateway-id 5f8e1234-abcd-4ef0-9876-0123456789ab --gateway-id tgw-0a1b2c3d4e5f67890 \
  --add-allowed-prefixes-to-direct-connect-gateway cidr=10.0.0.0/14 cidr=10.100.0.0/16 \
  --query 'directConnectGatewayAssociation.associationState' --output text
# Expected: associating   (takes several minutes; the TGW then gets a DX gateway attachment, 💰 $0.07/h)

# On a real connection: create a transit VIF (needs dxcon-... from your order)
aws directconnect create-transit-virtual-interface --connection-id dxcon-<YOUR_CONNECTION_ID> \
  --new-transit-virtual-interface 'virtualInterfaceName=bhiwandi-transit-a,vlan=101,asn=65020,mtu=8500,directConnectGatewayId=5f8e1234-abcd-4ef0-9876-0123456789ab,addressFamily=ipv4' \
  --query 'virtualInterface.virtualInterfaceState' --output text
# Expected: pending   → available once BGP comes up

# Check BGP health of all VIFs
aws directconnect describe-virtual-interfaces \
  --query 'virtualInterfaces[].[virtualInterfaceName,virtualInterfaceState,bgpPeers[0].bgpStatus]' --output text
# Expected: bhiwandi-transit-a  available  up
```

Compare VPN and DX cost for your traffic: `python3 code/cli/hybrid_cost.py --gb-out 20000` ([hybrid_cost.py](code/cli/hybrid_cost.py)).

### 6c. Terraform 🔴 (reference, not applied)

[code/terraform/](code/terraform/) creates the DX gateway, associates it with an existing TGW with allowed prefixes, creates transit VIFs on connection IDs you supply, and adds `ConnectionState` / `VirtualInterfaceBpsEgress` alarms.

```hcl
resource "aws_dx_gateway" "this" {
  name            = "${var.project}-dxgw"
  amazon_side_asn = var.dxgw_asn # 64513, different from the TGW's 64512
}

resource "aws_dx_gateway_association" "tgw" {
  dx_gateway_id         = aws_dx_gateway.this.id
  associated_gateway_id = var.transit_gateway_id
  allowed_prefixes      = var.allowed_prefixes # what the warehouse learns: ["10.0.0.0/14", "10.100.0.0/16"]
}

resource "aws_dx_transit_virtual_interface" "this" {
  for_each       = var.dx_connections # { a = { connection_id = "dxcon-...", vlan = 101 }, b = {...} }
  connection_id  = each.value.connection_id
  dx_gateway_id  = aws_dx_gateway.this.id
  name           = "${var.project}-transit-${each.key}"
  vlan           = each.value.vlan
  address_family = "ipv4"
  bgp_asn        = var.onprem_asn
  mtu            = 8500
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- DX is private but **not encrypted**. ShopFast uses **MACsec** on 10 Gbps links, or **Private IP VPN** over the transit VIF for card data.
- Advertise only needed prefixes (**allowed prefixes**), filter what you accept from on-prem, use BGP MD5 authentication.
- DX resources live in the **network account**; changes go through Terraform + review.

### 📈 Scalability & HA
- **High resiliency**: 2 connections at 2 Mumbai locations, plus S2S VPN on the TGW as the last fallback.
- Size links so that **one** link can carry all traffic if the other fails (each link < 50% busy).
- Through the DXGW, the same links also reach the **Singapore DR** TGW.

### 👀 Monitoring & alerts
- CloudWatch `AWS/DX`: `ConnectionState` (1 = up), `ConnectionBpsEgress/Ingress`, `ConnectionLightLevelRx`, `VirtualInterfaceBpsEgress`.
- Alarm: `ConnectionState` < 1 for 1 minute → page on-call; light level dropping → call the telecom before it fails.
- Test failover every quarter: **Direct Connect failover testing** lets you bring a VIF's BGP session down on purpose.

### 💰 Cost (ap-south-1, approx., high resiliency, 1 Gbps × 2)

| Item | Monthly |
|---|---|
| 2 × 1 Gbps dedicated ports × $0.30 × 730 h | ~$438 |
| TGW DX gateway attachment × $0.07 × 730 h | ~$51 |
| Data out 20 TB × ~$0.045/GB (Mumbai DX location) | ~$900 |
| TGW data processing 20 TB × $0.02 | ~$400 |
| Backup S2S VPN + its TGW attachment | ~$88 |
| **AWS total** | **~$1,877/month** + telecom circuits + cross-connects |

Same 20 TB over two VPN connections: ~$1,950 internet data out (tiered ~$0.109 then ~$0.085/GB) + ~$400 TGW processing + ~$175 VPN and attachment hours = **~$2,520**, with internet jitter. Run `python3 code/cli/hybrid_cost.py --gb-out 20000` to reproduce both totals. DX gets cheaper as traffic grows.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| One DX connection in production | Fibre cut = full outage | 2 locations, or DX + VPN backup |
| Assuming DX is encrypted | Compliance finding | MACsec or IPsec over DX |
| Ordering DX a week before go-live | Weeks of delay | Start with VPN, add DX later |
| Two links at one location called "HA" | Building/power issue kills both | Second **location** |
| Advertising too many prefixes | BGP session goes down when the limit is hit | Summarise routes; check VIF prefix quotas |
| Forgetting port-hours start after 90 days anyway | Paying for an idle port | Plan the cross-connect quickly or cancel |
| Backup VPN never tested | Fails on the day you need it | Quarterly failover test |

---

## 9. 🧪 Practice lab

DX can't run in a lab. [Lab 3 Part B](../labs.md#part-b-paper-design-direct-connect--client-vpn) is a **paper design**: resilience model, VIF type, allowed prefixes, failover order, and a cost estimate with [hybrid_cost.py](code/cli/hybrid_cost.py) (free, runs offline). Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **A company needs consistent 5 Gbps to AWS within 2 weeks. DX takes 6 weeks. What now?** S2S VPN on a TGW with ECMP (or 5 Gbps large tunnels) now; DX when ready, keep VPN as backup.
2. **One DX in Mumbai must reach VPCs in Mumbai and Singapore through TGWs. How?** Transit VIF → DX gateway → associate both TGWs.
3. **Highest DX resilience for a critical workload?** Maximum resiliency: two connections at each of two DX locations (99.99% SLA).
4. **DX traffic must be encrypted. Two options?** MACsec on supported dedicated connections, or Site-to-Site VPN (Private IP VPN) over the DX transit VIF.
5. **Both DX and VPN advertise 172.20.0.0/16. Which path does AWS use?** DX (preferred over VPN for the same prefix). VPN takes over only if DX routes disappear.

---

## 11. 📝 Cheat sheet

- Dedicated (1/10/100/400G) vs hosted (50M–25G, partner). VIFs: private, transit (→ DXGW → TGW), public.
- DXGW is global. Not encrypted → MACsec / VPN over DX. HA = 2 locations (+ VPN backup).
- Mumbai: 1G port $0.30/h, 10G $2.25/h, DTO ~$0.045+/GB. Weeks to provision.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Back to:** [topic overview and comparison](../README.md) · **Practice:** [labs.md](../labs.md)
