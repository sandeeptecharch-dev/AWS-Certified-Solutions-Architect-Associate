# 2.9 VPC Connectivity Options: how ShopFast's VPCs, warehouse and staff talk to each other

| | |
|---|---|
| **Level** | Beginner → Intermediate → Advanced (each concept file labels its parts) |
| **Prerequisites** | [2.1 VPC CIDR](../01-vpc-cidr/notes.md) (overlap!), [2.4 Route tables](../04-route-tables/notes.md), [2.8 VPC endpoints](../08-vpc-endpoints/notes.md); AWS CLI v2 signed in via `aws configure sso` |
| **Estimated cost** | Reading: free. VPC peering: **no hourly charge** (data across AZs ~$0.01/GB each way). 💰 **Transit Gateway, Site-to-Site VPN, Client VPN and Direct Connect all bill per hour.** Lab 1: resources free, ~$0.30 of Reachability Analyzer runs. Lab 2: 💰 ~$0.21/hour + ~$0.30 of analyses (≈ $0.50 for one hour). Lab 3: 💰 ~$0.19/hour. |
| **Time** | 2–3 hours for all five concepts and the labs |

**🎓 Learning outcomes.** After this topic you can:

1. Connect two VPCs with **VPC peering**, and explain why it is **not transitive** and **fails on overlapping CIDRs**.
2. Replace a mesh of peerings with an **AWS Transit Gateway** hub, and split prod from dev with **TGW route tables**.
3. Link an office or warehouse to AWS with **AWS Site-to-Site VPN** (2 tunnels, BGP, failover).
4. Give remote staff secure access with **AWS Client VPN** (split tunnel, SSO, authorization rules).
5. Explain **AWS Direct Connect** (DX), its resilience models, and why VPN is still its best backup.
6. Pick the right option for a scenario, and estimate its monthly cost in `ap-south-1` (Mumbai).

> ⚠️ The scripts and Terraform in this topic were written and checked **offline** (`terraform validate`, `bash -n`, Python compile). They have **not been run against a live AWS account**. Client VPN and Direct Connect code is reference code: it needs a certificate / a real DX port and was not deployed at all. Read each script before you run it.

---

## 🎯 Why this topic matters

> **Monday, 9:30 AM.** ShopFast has grown to 20 VPCs, a warehouse in Bhiwandi and 300 remote staff.
> A new payments VPC was peered to "shared-services", which is peered to "prod". The team expected payments to reach prod **through** shared-services. Nothing worked.
> VPC peering is **not transitive**. That one rule decided ShopFast's whole network design.

## 🧠 The big analogy: one gated society, many ways in

Our VPC is a **gated housing society** (from lesson 2.2). Now ShopFast owns many societies, plus a warehouse and staff who work from home.

| Real world | AWS option | One-line meaning |
|---|---|---|
| A private **footbridge** between two societies | **VPC peering** | 1-to-1 private link. You can't walk *through* one society to reach a third |
| A **central bus terminal** every society connects to once | **Transit Gateway** (TGW) | Hub-and-spoke router for 1000s of VPCs and on-prem links |
| An **armoured van** on the public highway between the warehouse and the society | **Site-to-Site VPN** | Encrypted tunnels (IPsec) over the internet, live in minutes |
| A **personal security pass** each employee shows from home | **Client VPN** | Laptop-to-VPC VPN for people, with SSO login |
| A **private expressway** built only for you | **Direct Connect** (DX) | Dedicated fibre from your data centre to AWS. Steady speed, weeks to set up |

## 🗺️ ShopFast connectivity map (the target design)

```mermaid
flowchart LR
  subgraph AWS["AWS ap-south-1 (Mumbai)"]
    TGW(("Transit Gateway<br/>shopfast-tgw"))
    PROD["prod VPC<br/>10.0.0.0/16"]
    STG["staging VPC<br/>10.1.0.0/16"]
    DEV["dev VPC<br/>10.2.0.0/16"]
    SHR["shared-services VPC<br/>10.100.0.0/16<br/>(endpoints, CI runners)"]
    PAY["payments VPC<br/>10.3.0.0/16"]
    CVPN["Client VPN endpoint<br/>clients 172.21.0.0/22"]
    PROD --- TGW
    STG --- TGW
    DEV --- TGW
    SHR --- TGW
    PAY --- TGW
    CVPN --> SHR
  end
  WH["Bhiwandi warehouse<br/>172.20.0.0/16"] == "Direct Connect 1 Gbps (primary)" ==> TGW
  WH -. "Site-to-Site VPN (backup)" .-> TGW
  STAFF["Remote staff laptops"] -. "Client VPN (SSO)" .-> CVPN
  SG["Singapore DR VPC<br/>10.16.0.0/16"] --- PEER{{"TGW peering"}} --- TGW
  ANA["analytics VPC 10.4.0.0/16"] == "VPC peering<br/>(heavy, same-AZ traffic)" === PROD
```

## ⚖️ The one comparison table to remember

| | VPC peering | Transit Gateway | Site-to-Site VPN | Client VPN | Direct Connect |
|---|---|---|---|---|---|
| Connects | VPC ↔ VPC | Many VPCs + VPN + DX | On-prem **network** ↔ AWS | **One user's laptop** ↔ AWS | On-prem DC ↔ AWS |
| Path | AWS backbone | AWS backbone | Public internet, IPsec encrypted | Public internet, TLS (OpenVPN) | Private fibre |
| Transitive? | ❌ No | ✅ Yes (route tables) | Via TGW | Via its routes | Via DX gateway + TGW |
| Overlapping CIDRs | ❌ Not allowed | ❌ Not routable | ❌ Must not overlap | Client CIDR must not overlap | ❌ Must not overlap |
| Bandwidth | No limit beyond instance | Up to 100 Gbps per VPC attachment per AZ | 1.25 Gbps per tunnel (5 Gbps "large" tunnels on TGW) | Per user, shared endpoint | 50 Mbps (hosted) to 100 Gbps (400 Gbps at some locations) |
| Time to set up | Minutes | Minutes | Minutes (+ router config) | An hour (certs, SSO) | **Weeks to months** |
| 💰 Mumbai price (approx.) | $0 per hour; $0.01/GB each way across AZs | $0.07/hour **per attachment** + $0.02/GB | $0.05/hour per connection + data out | $0.15/hour per subnet association + $0.05/hour per connected user | 1 Gbps dedicated port $0.30/hour + $0.045–0.16/GB out |
| HA built in | Yes (no single box) | Yes (multi-AZ) | 2 tunnels in 2 AZs; your router is the weak point | Associate 2 subnets in 2 AZs | **No**: you buy 2+ connections at 2 locations |

Prices are from the AWS price list API for `ap-south-1`, December 2026. Always check the [VPC pricing](https://aws.amazon.com/vpc/pricing/), [Transit Gateway pricing](https://aws.amazon.com/transit-gateway/pricing/), [VPN pricing](https://aws.amazon.com/vpn/pricing/) and [Direct Connect pricing](https://aws.amazon.com/directconnect/pricing/) pages.

### 🧭 Decision guide in 6 questions

```mermaid
flowchart TD
  Q1{"Who needs access?"} -->|"A person on a laptop"| CV["Client VPN"]
  Q1 -->|"A whole network"| Q2{"VPC or on-prem?"}
  Q2 -->|"VPC to VPC"| Q3{"How many VPCs?"}
  Q3 -->|"2-3, simple, no transit"| PE["VPC peering"]
  Q3 -->|"Many, or need transit / central inspection"| TG["Transit Gateway"]
  Q2 -->|"On-prem to AWS"| Q4{"Need steady high bandwidth,<br/>low jitter, or lots of data?"}
  Q4 -->|"No / need it today"| VPN["Site-to-Site VPN"]
  Q4 -->|"Yes"| DX["Direct Connect<br/>+ VPN as backup"]
  PE -.->|"CIDRs overlap?"| PL["Re-IP, or PrivateLink (2.8)"]
```

## 📚 Reading path (one concept per folder)

| Step | Concept | What you learn | Code |
|---|---|---|---|
| 1 | [01-vpc-peering](01-vpc-peering/notes.md) | Requester/accepter, routes on both sides, non-transitive, overlap, cross-account and inter-Region, SG referencing | Terraform (3 VPCs, A↔B↔C) + CLI lab + `peering_audit.py` |
| 2 | [02-transit-gateway](02-transit-gateway/notes.md) | Attachments, TGW route tables, association vs propagation, segmentation, appliance mode, RAM sharing, TGW peering | Terraform hub + prod/dev isolation + CLI lab + `tgw_cost.py` |
| 3 | [03-site-to-site-vpn](03-site-to-site-vpn/notes.md) | Customer gateway, VGW vs TGW, 2 tunnels, static vs BGP, ECMP, 5 Gbps tunnels, VPN Concentrator, monitoring | Terraform VPN on TGW + CLI lab + `vpn_status.py` |
| 4 | [04-client-vpn](04-client-vpn/notes.md) | Endpoint, client CIDR, mutual TLS vs SAML SSO, authorization rules, split tunnel, revocation | Terraform reference (untested) |
| 5 | [05-direct-connect](05-direct-connect/notes.md) | Dedicated vs hosted, locations, VIFs (private / transit / public), DX gateway, resilience models, MACsec, VPN backup | Terraform reference (untested) + `hybrid_cost.py` |
| 6 | [labs.md](labs.md) → [solutions.md](solutions.md) | 3 labs: Easy (peering), Medium (TGW hub), Real-world (hybrid VPN + paper DX/Client VPN design) | |
| 7 | [cheatsheet.md](cheatsheet.md) | One-page revision | |

## 📁 Folder map

```
09-vpc-connectivity/
├── README.md               # this file: overview, comparison, decision guide
├── 01-vpc-peering/         # notes.md + code/terraform + code/cli
├── 02-transit-gateway/     # notes.md + code/terraform + code/cli
├── 03-site-to-site-vpn/    # notes.md + code/terraform + code/cli
├── 04-client-vpn/          # notes.md + code/terraform (reference, untested)
├── 05-direct-connect/      # notes.md + code/terraform (reference, untested) + code/cli/hybrid_cost.py
├── labs.md  solutions.md  cheatsheet.md
└── linkedin-post.md  linkedin-image.svg  linkedin-image.png   # in the lesson zip
```

---

**Next topic:** 2.10 Route 53. Now that every ShopFast network can reach every other one, the next question is naming: how does `shopfast.com` (and `orders.internal.shopfast`) find the healthy Region, and how does the warehouse resolve private AWS names over the VPN? That is Route 53 and its Resolver endpoints.
