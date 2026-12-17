# 2.9 VPC Connectivity Options: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [README.md](README.md) and the concept notes; AWS CLI v2 signed in with `aws configure sso`; permission to create VPC, TGW, VPN and CloudWatch resources; Terraform ≥ 1.10 (optional); Python 3 + `boto3` for the helpers |
| **Estimated cost** | Lab 1: resources **free**, plus $0.10 per Reachability Analyzer run (~$0.30). Lab 2: 💰 ~$0.21/hour + ~$0.30 of analyses (≈ $0.50 for one hour). Lab 3: 💰 ~$0.19/hour (Part B is paper, free). |
| **Region** | `ap-south-1` (Mumbai) |

**🎓 Outcomes:** prove peering's non-transitive rule, build and segment a Transit Gateway, create a production-style VPN to the warehouse, and design Direct Connect + Client VPN on paper.

> ⚠️ **Cost warning.** VPC peering is free. **Transit Gateway attachments ($0.07/hour each), Site-to-Site VPN ($0.05/hour), Client VPN ($0.15/hour per association + $0.05/hour per user) and Direct Connect (port-hours + data) all cost money** from the minute they exist. Reachability Analyzer costs **$0.10 per analysis**. Run every 🧹 Cleanup the same day and set an [AWS Budget](https://console.aws.amazon.com/billing/home#/budgets) alert at $5 first.
>
> **Untested:** every script and Terraform file was checked offline only (`bash -n`, `shellcheck`, `py_compile`, `terraform validate`). Nothing was run against a live AWS account. **Client VPN and Direct Connect can't be run in a lab**: they are covered by a paper exercise (Lab 3 Part B).

---

## 🟢 Lab 1 (Easy): VPC peering and the non-transitive rule

**Goal:** build prod ↔ shared ↔ payments, then prove that payments **can't** reach prod through shared-services.

**Cost:** VPCs, peerings and unattached ENIs are free. 💰 2–3 Reachability Analyzer runs = $0.20–0.30.

### Part A: paper (5 minutes, free)

1. ShopFast wants a full mesh of 8 VPCs with peering. How many peering connections? How many route entries (one per direction)?
2. Which of these pairs **can't** be peered? Why?
   - prod `10.0.0.0/16` and QuickCart (acquired) `10.0.0.0/16`
   - staging `10.1.0.0/16` and analytics `10.4.0.0/16`
   - dev `10.2.0.0/16` and a default VPC `172.31.0.0/16`
   - shared `10.100.0.0/16` and a test VPC `10.100.128.0/17`
3. Payments (peered only with shared-services) wants to use shared-services' NAT gateway for internet access. Will it work?

### Part B: build and test (CLI)

```bash
cd 01-vpc-peering/code/cli
./create-peering-lab.sh          # 3 VPCs + 2 peerings, routes on both sides (free)
python3 peering_audit.py         # read-only audit: routes on both sides? overlap? mesh size?
./reachability-test.sh           # 💰 $0.20: payments->shared and payments->prod
```

**Steps:**

1. Run `create-peering-lab.sh`. Note the three VPC IDs and two `pcx-…` IDs.
2. Open **VPC → Peering connections**: both are **Active**.
3. Open the route table `shopfast-lab291-shared-app`. It has **two** peering routes (to prod and to payments).
4. Run `peering_audit.py`. All peerings should show "routes on 2 side(s)".
5. Run `reachability-test.sh`.
6. **Fix it:** add a direct peering prod ↔ payments with routes on both sides (copy the `peer` line pattern in the script, or use the console), then run `./reachability-test.sh fix`.
7. **Break it on purpose:** delete the payments → shared route (`aws ec2 delete-route --route-table-id <RT_payments> --destination-cidr-block 10.100.0.0/16`) and run `peering_audit.py` again.

**✅ Expected result:**

| Test | Expected |
|---|---|
| payments → shared | `NetworkPathFound=True` |
| payments → prod (before fix) | `NetworkPathFound=False` (no route to 10.0.0.0/16 in payments' table; a route via `pcx-shared` would also fail, because peering is not transitive) |
| payments → prod (after fix) | `True` |
| Audit after step 7 | `❌ ... NO route to the peering in vpc-...` |

**Terraform alternative:** [01-vpc-peering/code/terraform](01-vpc-peering/code/terraform/) builds the same lab; `terraform output -raw reachability_commands` prints the tests.

### 🧹 Cleanup

```bash
./cleanup.sh     # deletes Reachability paths, peerings, ENIs, SGs, subnets, route tables, VPCs
aws ec2 describe-vpcs --filters Name=tag:Project,Values=shopfast-lab291 --query 'Vpcs[].VpcId'   # expect []
```

---

## 🟡 Lab 2 (Medium): Transit Gateway hub with prod / dev isolation

**Goal:** replace peerings with a TGW hub, and make sure **dev can reach shared-services but never prod**.

**Cost:** 💰 3 VPC attachments × $0.07/hour ≈ **$0.21/hour**, plus $0.30 for 3 analyses. Total about **$0.50 if you finish in one hour**.

### Part A: paper (free)

ShopFast has 20 VPCs, a VPN to the warehouse and a DX gateway.
1. How many TGW attachments? What is the attachment cost per month in Mumbai?
2. Run `python3 02-transit-gateway/code/cli/tgw_cost.py --vpcs 20 --tb-per-month 30 --extra-attachments 2`. Which is cheaper in AWS fees, the mesh or the TGW? Which would you choose, and why?
3. Fill in the table: which TGW route table is each attachment **associated** with, and which tables does it **propagate** into? (prod, payments, staging, dev, shared, warehouse VPN)

### Part B: build and test (CLI)

```bash
cd 02-transit-gateway/code/cli
./create-tgw-lab.sh       # 💰 starts ~$0.21/hour. Takes ~10 minutes (TGW + attachments)
./show-routes.sh          # free: what each TGW route table learned
./reachability-test.sh    # 💰 $0.30: prod->shared, dev->shared, dev->prod
```

**Steps:**

1. Run `create-tgw-lab.sh`. While it waits, open **VPC → Transit gateways** and watch the TGW go from *pending* to *available*.
2. Open **Transit gateway route tables**: three tables. Check **Associations** and **Propagations** tabs for each.
3. Run `show-routes.sh`. Compare `rt-prod` and `rt-nonprod`.
4. Run `reachability-test.sh`.
5. **Break it on purpose:** in the console, add a **propagation** of the prod attachment into `rt-nonprod`. Run `show-routes.sh`. What does `rt-nonprod` now say for `10.0.0.0/16`? (Hint: a static route beats a propagated one for the same prefix.) Remove the propagation again.
6. **Explain:** why does the VPC route table need `10.0.0.0/8 → tgw` even though the TGW has its own route tables?

**✅ Expected result:**

| Test | Expected | Why |
|---|---|---|
| `rt-prod` routes | 10.0.0.0/16 and 10.100.0.0/16 propagated | prod + shared only |
| `rt-nonprod` routes | 10.2.0.0/16, 10.100.0.0/16 propagated; **10.0.0.0/16 blackhole** | dev never reaches prod |
| prod → shared | `True` | |
| dev → shared | `True` | |
| dev → prod | `False`, explanation mentions the TGW route table / blackhole | Segmentation works |

**Terraform alternative:** [02-transit-gateway/code/terraform](02-transit-gateway/code/terraform/) (2 AZs, drop alarms included).

### 🧹 Cleanup

```bash
./cleanup.sh    # attachments → TGW route tables → TGW → VPC resources (takes ~5-10 minutes)
aws ec2 describe-transit-gateways --filters Name=tag:Project,Values=shopfast-lab292 \
  --query 'TransitGateways[].State'      # expect [] or ["deleted"]
```

⚠️ Check **VPC → Transit gateway attachments** too: any attachment left = $51/month.

---

## 🔴 Lab 3 (Real-world): ShopFast hybrid network (VPN on TGW + DX + Client VPN design)

**Scenario:** the Bhiwandi warehouse (`172.20.0.0/16`) needs stock sync with prod today. In three months a Direct Connect will arrive. 300 staff also need remote access.

### Part A: the warehouse VPN on a Transit Gateway (CLI, 💰 ~$0.19/hour)

Your own internet connection plays the "warehouse router". There is no IPsec device there, so the tunnels will stay **DOWN**. You still practise everything AWS-side.

```bash
cd 03-site-to-site-vpn/code/cli
./create-vpn-lab.sh                       # TGW, prod VPC, CGW = your public IP, BGP VPN, route tables, alarms
python3 vpn_status.py                     # tunnels, routing type, alarms, warnings
./download-config.sh                      # router config (contains pre-shared keys! chmod 600)
```

**Steps:**

1. Run `create-vpn-lab.sh` (about 10 minutes). Note the VPN ID and the two **outside IPs** (two AWS endpoints, two AZs).
2. Run `vpn_status.py`. Both tunnels are **DOWN** with an alarm each.
3. Run `download-config.sh` and find in the file: the two outside IPs, the inside /30 networks, the BGP neighbour IPs and AWS's ASN (64512).
4. Open **CloudWatch → Alarms**: both `TunnelState` alarms are in **ALARM**. That is exactly what on-call would see if the warehouse router died.
5. Open the TGW route table `rt-prod`. Is `172.20.0.0/16` there? Why not? (Hint: BGP only advertises routes when a tunnel is UP.)
6. In the VPC route table, check `172.20.0.0/16 → tgw-…` exists.
7. **Stretch (untested, optional):** on a Linux machine that really owns your public IP (not behind CGNAT), install strongSwan, use the config to bring tunnel 1 UP, and watch `vpn_status.py` print a warning that only one tunnel is UP.

**✅ Expected result:** VPN *available*, tunnels *DOWN*, 2 alarms in ALARM, config file with both tunnels, VPC route to the warehouse present, no warehouse route in `rt-prod` until BGP is up.

**Terraform alternative:** [03-site-to-site-vpn/code/terraform](03-site-to-site-vpn/code/terraform/) adds hardened tunnel options, PSKs in Secrets Manager and tunnel logs.

### Part B: Paper design (Direct Connect + Client VPN)

Free. Use [05-direct-connect/notes.md](05-direct-connect/notes.md), [04-client-vpn/notes.md](04-client-vpn/notes.md) and the cost helper.

1. **Resilience:** the warehouse must survive a fibre cut *and* a whole DX location outage. Pick a resilience model, how many connections and locations, and what the VPN does.
2. **VIF type:** private, transit or public VIF? Where does it end (VGW, DX gateway, TGW)?
3. **Prefixes:** what should `allowed_prefixes` advertise to the warehouse? (ShopFast VPCs are 10.0.0.0/16 to 10.3.0.0/16 and 10.100.0.0/16.)
4. **Failover:** DX and VPN both carry `172.20.0.0/16`. Which path does AWS prefer? What happens when both DX links fail?
5. **Encryption:** the auditors say card data must be encrypted in transit, even on DX. Two options?
6. **Cost:** run `python3 05-direct-connect/code/cli/hybrid_cost.py --gb-out 20000`. Which is cheaper in AWS fees at 20 TB/month? Try `--gb-out 2000`. Where is the break-even roughly?
7. **Client VPN for 300 staff:** choose a client CIDR, the number of associations, the login method, split tunnel on/off, and write the authorization rules for groups `devops` (staging + shared) and `support` (admin tools 10.100.32.0/20 only). Estimate the monthly cost if 300 people connect 8 hours a day, 22 days a month.
8. **Alternative:** 40 of those staff only ever open a shell on EC2. What would you give them instead, and what does it save?

### 🧹 Cleanup (Part A)

```bash
cd 03-site-to-site-vpn/code/cli
./cleanup.sh     # alarms → VPN (wait) → customer gateway → attachments → TGW → VPC; deletes local config files
aws ec2 describe-vpn-connections --filters Name=tag:Project,Values=shopfast-lab293 \
  --query 'VpnConnections[].State'      # expect [] or ["deleted"]
```

⚠️ Delete any downloaded `vpn-config-*.txt` copies you made elsewhere: they hold pre-shared keys.

---

**Answers:** [solutions.md](solutions.md) · **Revision:** [cheatsheet.md](cheatsheet.md)
