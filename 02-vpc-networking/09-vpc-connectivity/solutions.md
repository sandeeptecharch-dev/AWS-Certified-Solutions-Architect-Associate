# 2.9 VPC Connectivity Options: Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Check your answers and understand *why* each one is right |

---

## 🟢 Lab 1: VPC peering

### Part A

1. **8 VPCs, full mesh:** 8 × 7 / 2 = **28 peerings**, and **56 route entries** (one per direction, more if each VPC has several route tables). This is why ShopFast moved to a TGW.
2. **Can't be peered:**
   - prod `10.0.0.0/16` ↔ QuickCart `10.0.0.0/16`: **identical** ranges. Re-IP QuickCart (lesson 2.1 plan), or expose only the needed service with **PrivateLink**.
   - shared `10.100.0.0/16` ↔ test `10.100.128.0/17`: the /17 sits **inside** the /16, so they overlap.
   - staging ↔ analytics and dev ↔ `172.31.0.0/16`: **fine**, no overlap.
3. **No.** Peering has **no edge-to-edge routing**: payments can't use shared-services' NAT gateway, IGW, VPN, DX or gateway endpoint. Options: a NAT in payments, or a **central egress VPC behind a Transit Gateway**.

### Part B

- payments → shared = `True`: direct peering, routes on both sides, SG allows 443 from 10.0.0.0/8.
- payments → prod = `False`: payments' route table has no route to 10.0.0.0/16. Even if you add `10.0.0.0/16 → pcx-shared-payments`, AWS drops the traffic at the shared VPC: **peering never forwards traffic for a third VPC**.
- After adding a direct prod ↔ payments peering with routes on both sides: `True`.
- Step 7: the audit flags the missing route on the payments side. In real life this shows up as **timeouts** (requests arrive, replies have no path back).

---

## 🟡 Lab 2: Transit Gateway

### Part A

1. **22 attachments** (20 VPCs + VPN + DX gateway). 22 × $0.07 × 730 ≈ **$1,124/month** before data processing.
2. `tgw_cost.py` shows the mesh is cheaper in AWS fees (~$360 vs ~$2,084/month at 30 TB with the 2 extra attachments). ShopFast still picks the **TGW**: 190 peerings and ~380 routes are not manageable, the VPN and DX can be shared by every VPC only through a TGW (peering has no transit), and segmentation is one route table change. Keep a heavy two-VPC flow (prod ↔ analytics) on peering to cut the $0.02/GB.
3. Association / propagation:

| Attachment | Associated with | Propagates into |
|---|---|---|
| prod | `rt-prod` | `rt-prod`, `rt-shared`, `rt-onprem` |
| payments | `rt-prod` | `rt-prod`, `rt-shared`, `rt-onprem` |
| staging | `rt-nonprod` | `rt-nonprod`, `rt-shared` |
| dev | `rt-nonprod` | `rt-nonprod`, `rt-shared` |
| shared | `rt-shared` | `rt-prod`, `rt-nonprod`, `rt-shared`, `rt-onprem` |
| warehouse VPN | `rt-onprem` | `rt-prod`, `rt-shared` |

### Part B

- `rt-nonprod` has `10.0.0.0/16 static blackhole`, so dev → prod is `False`.
- Step 5: after propagating prod into `rt-nonprod`, the table still shows the **static blackhole** as the active route for 10.0.0.0/16. For the **same prefix, a static route wins over a propagated one**. That is why the blackhole is a good "belt and braces" guard. (Without the blackhole, dev would now reach prod: one click breaks segmentation, so restrict who can edit TGW route tables.)
- Step 6: there are **two routing layers**. The VPC route table decides whether a packet even goes to the TGW; the TGW route table decides which attachment it leaves by. Missing either = no traffic.

---

## 🔴 Lab 3: Hybrid

### Part A

- Tunnels **DOWN** is correct: nothing at your public IP answers IKE.
- The config file shows **two outside IPs** (AWS endpoints in two AZs), two inside `/30` networks from `169.254.x.x`, BGP neighbours (AWS side `.1`, your side `.2`), AWS ASN **64512** and your ASN **65020**.
- `rt-prod` has **no** `172.20.0.0/16`: the VPN uses **BGP**, and routes are only learned when a BGP session is up inside a tunnel. With static routing you would type the route yourself (and lose ECMP and automatic failover).
- Both alarms in ALARM is what on-call would see if the warehouse router failed. In production each alarm pages on-call through SNS.

### Part B

1. **Resilience:** **High resiliency**: one 1 Gbps dedicated connection at **each of two** Mumbai DX locations (different buildings), each to a different warehouse router. **Site-to-Site VPN** on the same TGW stays as the last fallback. For card data or a 99.99% target: **Maximum resiliency** (2 connections at each of 2 locations).
2. **Transit VIF** on each connection → **Direct Connect gateway** (global) → associated with `shopfast-tgw`. One DX path reaches every attached VPC, and the same DXGW can later reach the Singapore DR TGW.
3. **allowed_prefixes:** summarise: `10.0.0.0/14` (covers 10.0–10.3) and `10.100.0.0/16`. Short lists stay well under the VIF prefix limits and hide ranges the warehouse should never see (dev could be excluded by not including it).
4. **Failover:** for the same prefix, AWS prefers **DX over VPN**. If DX link A fails, BGP moves traffic to DX link B. If both fail, DX routes disappear and the **VPN routes take over** automatically (at internet speed). Test it every quarter with DX failover testing.
5. **Encryption on DX:** **MACsec** on supported dedicated connections (10/100/400 Gbps), or **IPsec Site-to-Site VPN over the DX transit VIF** (Private IP VPN).
6. **Cost:** at **20 TB/month**: VPN ≈ **$2,524**, DX ≈ **$1,877** (AWS fees only). At **2 TB/month**: VPN ≈ $434, DX ≈ $707. Break-even is roughly **6–7 TB/month** (port-hours vs the internet/DX data-out price difference). Add the telecom circuit and cross-connect to the DX side. DX is chosen mainly for **steady bandwidth and low jitter**; cost becomes a bonus as traffic grows.
7. **Client VPN for 300 staff:**
   - Client CIDR **172.21.0.0/22** (from the 2.1 plan; no overlap with VPCs, the warehouse 172.20.0.0/16 or home Wi-Fi 192.168.x.x). /22 is the smallest allowed; consider /21 for growth.
   - **2 associations** (2 AZs) in the shared-services VPC.
   - **SAML SSO** with MFA via IAM Identity Center. Off-boarding = disable the user once.
   - **Split tunnel ON**, so YouTube doesn't flow through ShopFast's NAT.
   - Rules: `devops` → `10.1.0.0/16`, `10.100.0.0/16`; `support` → `10.100.32.0/20`. Routes in the endpoint for 10.1.0.0/16 (through the VPC's TGW route). Nobody → prod.
   - Cost: 2 × $0.15 × 730 = **$219** + 300 × 8 × 22 × $0.05 = **$2,640** → **≈ $2,860/month**.
8. **SSM Session Manager** for the 40 shell-only users: free, no VPN client, no open ports, every session logged. Saves about 40 × 176 h × $0.05 ≈ **$352/month** of Client VPN connection-hours.

---

**Back to:** [labs.md](labs.md) · [cheatsheet.md](cheatsheet.md) · [README.md](README.md)
