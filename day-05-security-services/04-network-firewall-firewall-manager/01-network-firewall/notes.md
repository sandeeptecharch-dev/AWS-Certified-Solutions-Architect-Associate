# 11.4.1 AWS Network Firewall: the checkpost with a baggage scanner

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [Topic README](../README.md); [2.4 Route tables](../../../02-vpc-networking/04-route-tables/notes.md); [2.9 Transit Gateway](../../../02-vpc-networking/09-vpc-connectivity/README.md) |
| **Estimated cost** | 💰 Mumbai: **$0.395/hour per endpoint (~$288/month)** + **$0.065/GB**. Extra endpoint in another VPC: $0.158/hour. TLS inspection: +$0.38/hour per endpoint. Active threat defense: +$0.005/GB. Rule groups and policies alone: no charge |
| **Learning outcomes** | Write domain and Suricata rules; build a default-deny policy; route traffic symmetrically; choose central or per-VPC; read alerts; keep the bill under control |

> ⚠️ Code in this folder was checked offline only. It has not been run on a live AWS account. Prices are from the AWS price list, December 2026.

---

## 1. 🎯 Why this matters

> A poisoned npm package in ShopFast's `reviews-service` sent secrets to `cdn-metrics-sync.example` over HTTPS. The security group said "443 to anywhere is fine", so it left the building **for 19 days**.
> With Network Firewall in the path, that connection is dropped when the app says the domain name. The team gets an alert with the source IP: `10.0.48.77`. **19 days becomes 5 minutes.**

---

## 2. 🧠 Simple analogy

The society has **one road out**, and a **checkpost** on it.

| Checkpost | AWS Network Firewall |
|---|---|
| The checkpost building beside the road, one per gate | **Firewall endpoint**, one per Availability Zone (AZ) |
| The road signs that force every car through it | **Route tables** |
| The rule sheets on the wall | **Rule groups** |
| The folder that holds the sheets, in order | **Firewall policy** |
| "Where is this parcel going?" | Reading the **domain name** in the TLS handshake |
| Opening the parcel | **TLS inspection** (optional) |
| The guard's notebook | **Alert logs** and **flow logs** |

> 🔑 A checkpost beside an **empty road** is useless. If the route tables don't send traffic through the endpoint, you pay for a firewall that sees nothing.

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **AWS Network Firewall:** a managed firewall for a whole VPC (Virtual Private Cloud, your private network). AWS runs and scales it.
- **Firewall endpoint:** the "door" of the firewall in one AZ. It lives in its own small **firewall subnet** (a /28 is enough). 💰 Billed per hour.
- **Rule group:** a reusable list of rules. You set its **capacity** when you create it and **can't change it later**.
- **Firewall policy:** the rule groups plus the **default action** (what happens when nothing matches).
- **North-south traffic:** to and from the internet. **East-west traffic:** between your VPCs. **Egress:** traffic going out.

**How is it different from a security group?**

| | Security group | Network Firewall |
|---|---|---|
| Protects | One network interface | Everything routed through it |
| Understands | IP, port, protocol | + **domain names**, protocols, attack signatures |
| Block a domain? | ❌ No | ✅ Yes |
| Tells you *why* it blocked | ❌ (flow logs only say REJECT) | ✅ Alert log with rule and domain |
| Price | Free | 💰 Per hour + per GB |

### 🟡 Intermediate

**Two kinds of rules (Classic policy)**

- **Stateless:** looks at each packet alone, like a NACL. ShopFast uses it only to say "forward everything to the stateful engine".
- **Stateful:** remembers the whole connection. It uses **Suricata**, a popular open-source inspection engine.

**Three ways to write stateful rules**

| Way | Example | Good for |
|---|---|---|
| **Domain list** | allow `.github.com`, `api.razorpay.com` | Egress allow lists |
| **Standard (5-tuple)** | source, port, destination, port, protocol | Simple IP and port rules |
| **Suricata string** | `drop tcp $HOME_NET any -> $EXTERNAL_NET !443 (…)` | Everything else |

**Read one Suricata rule**

```
drop   tcp   $HOME_NET any  ->  $EXTERNAL_NET !443   (msg:"port is not 443"; flow:to_server; sid:1140004; rev:1;)
action proto  from       port    to            port    message in the log      who started it   unique rule number
```

- `$HOME_NET` = our side. **By default it is only the CIDR of the VPC the firewall sits in.**
- `$EXTERNAL_NET` = everything that is not `HOME_NET`.
- `flow:to_server` = the side that **started** the connection. It stops the rule from matching replies.

**Rule order: always choose strict**

| | Action order (old default) | **Strict order** ✅ |
|---|---|---|
| Who goes first? | All `pass` rules, then drop, reject, alert | Lowest priority number, then top to bottom |
| Default action | None: unmatched traffic **passes** | You choose, for example **drop + alert** |
| Easy to reason about? | Surprises | Reads like a checklist. AWS recommends it |

**Good default actions** (strict order): `aws:drop_established_app_layer_to_server` + `aws:alert_established_app_layer_to_server`.

- They let the connection start, wait until the client says which domain it wants, and then drop it if no rule allowed it.
- This "server-directed" version is the default for new policies since June 2026. The older one could drop harmless reply packets.
- ⚠️ `aws:drop_strict` drops everything unmatched, **even the TCP handshake**. Domain rules then never see a domain name, unless you also add rules that allow the handshake.

**Logs**

- **ALERT:** a rule with drop, reject or alert matched. Read this first. 
- **FLOW:** every connection. Large, so send it to S3.
- **TLS:** events from TLS inspection.

### 🔴 Advanced

**1. Three ways to deploy**

| Model | How | ShopFast |
|---|---|---|
| **Central, on the Transit Gateway** (TGW) | The firewall is a TGW attachment. AWS runs the inspection VPC for you | ✅ All spoke VPCs |
| **Central firewall, extra endpoints** | One firewall, **VPC endpoint associations** in other VPCs (up to 50 per AZ) at a lower hourly price | Isolated VPCs with their own internet gateway |
| **One firewall per VPC** (distributed) | Each VPC has its own | QuickCart, pushed by Firewall Manager |

**2. Symmetric routing.** Request and reply must pass the **same** firewall endpoint. Network Firewall does **not** support asymmetric routing.
- Your own inspection VPC on a TGW: turn on **appliance mode** on its attachment.
- Firewall attached natively to the TGW: appliance mode is **always on**.
- Firewall next to an internet gateway: add an **edge route table** to the gateway, so replies also go to the endpoint.

**3. The SNI can lie.** SNI (Server Name Indication) is the domain name the client writes in the TLS handshake. Malware can write `github.com` and connect to its own server. Three answers:
- **Resolved IP validation:** target type `AWS_ROUTE_53_RESOLVED_DOMAIN` also checks that the IP really came from a DNS answer for that domain.
- **TLS inspection:** the firewall decrypts, checks and encrypts again. Outbound needs your own CA certificate on every client. Some apps with pinned certificates break.
- **Active threat defense:** the AWS managed rule group `AttackInfrastructure` blocks servers AWS already knows are bad.

**4. Newer rule features (2026)**
- **Domain categories:** `aws_domain_category` and `aws_url_category` ("block gambling sites") without a list.
- **Container associations:** rules that follow ECS and EKS containers even when their IPs change.
- **NAT/Proxy firewall:** the firewall as an explicit web proxy, with the NAT gateway built in.

**5. Next Generation policies (November 2026).** AWS now recommends them for **new** firewalls, at no extra charge.

| | Classic policy | Next Generation policy |
|---|---|---|
| Engines | Stateless, then one stateful engine | **Firewall engine** (who may talk), then **IPS engine** (is it an attack?) |
| Default | You choose | Firewall engine: **drop**. IPS engine: pass |
| Rule limit | 30,000 stateful rules, shared | 30,000 firewall + 50,000 IPS rules |
| Terraform (AWS provider 6.75.0) | ✅ Supported | ❌ Not yet: console, API or CLI only |

> This lesson uses **Classic**, because Terraform supports it and existing firewalls use it. Classic policies stay supported. The ideas are the same: default deny, allow list, then threat rules.

**6. Stream exception policy.** What to do with a connection the firewall did not see from the start (after a change or failover): `DROP` (default, apps hang until timeout), `REJECT` (apps reconnect fast, ShopFast's choice) or `CONTINUE`.

---

## 4. 🗺️ Architecture diagram

### 4a. ShopFast: one firewall on the Transit Gateway

```mermaid
flowchart LR
  APP["prod app<br/>10.0.48.77"] -->|"1"| PRE["TGW route table<br/>pre-inspection<br/>0.0.0.0/0 → firewall"]
  PRE -->|"2"| FW{"🧳 Network Firewall"}
  FW -->|"3 allowed"| POST["TGW route table<br/>post-inspection"]
  FW -.->|"dropped"| LOG["ALERT log<br/>CloudWatch"]
  POST -->|"0.0.0.0/0"| EGR["Egress VPC<br/>NAT → internet"]
  POST -->|"10.3.0.0/16"| PAY["payments VPC"]
  EGR -.->|"reply also uses<br/>pre-inspection"| PRE
```

- **Only two TGW route tables.** Spokes and egress VPC use *pre-inspection*. The firewall uses *post-inspection*.
- The firewall sits **before** the NAT gateway, so logs show the real private IP of the app.

### 4b. The lab: one VPC, three route tables

```
 t3.micro 10.0.16.x ──► app route table:       0.0.0.0/0     → firewall endpoint
 firewall 10.0.0.0/28 ─► firewall route table:  0.0.0.0/0     → internet gateway
 internet gateway ────► EDGE route table:      10.0.16.0/24  → firewall endpoint   ◄── the one everybody forgets
```

### 4c. The order of ShopFast's rules

| Priority | Rule group | Result |
|---|---|---|
| 10 | AWS active threat defense | Known bad servers: drop |
| 100 | `baseline-deny` | Non-prod → prod or payments, outbound UDP, any port except 443: drop |
| 200 | `east-west-allow` | Prod app subnets → payments API on 443: pass |
| 300 | `egress-domains` | Domains on the allow list: pass |
| none | Default action | Everything else: drop + alert |

---

## 5. ⚖️ When to use / when NOT to use

| Need | Use | Not this |
|---|---|---|
| Allow servers to reach only named domains | **Network Firewall** | Security groups (no domain names) |
| Inspect traffic between VPCs for compliance (PCI DSS) | **Network Firewall** on the TGW | NACLs |
| Protect a website from SQL injection and bots | **AWS WAF** | Network Firewall |
| Block bad domains on a small budget | **Route 53 Resolver DNS Firewall** | Network Firewall (💰) |
| Keep S3 and DynamoDB traffic private | **VPC endpoints** ([2.8](../../../02-vpc-networking/08-vpc-endpoints/notes.md)) | Sending it through a firewall at $0.065/GB |
| Keep using your Palo Alto or Fortinet rules | **Gateway Load Balancer** + partner appliance | Rewriting everything |
| Find out *that* something is wrong | **GuardDuty** (11.5) | A firewall only knows your rules |
| A student project with one VPC | **Security groups + VPC endpoints** | Network Firewall (~$288/month) |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **VPC → Network Firewall → Rule groups → Create.** Stateful, **strict order**, domain list, allow `.amazonaws.com` and `.github.com`, capacity 100.
2. **Firewall policies → Create.** Choose strict order. Add the rule group. Keep the default drop, and add the matching alert action.
3. 🛑 Stop here for a free exercise. The next step starts the meter.
4. 💰 **Firewalls → Create firewall.** Pick the VPC, one AZ, the firewall subnet, and your policy.
5. When the status is **Ready**, change the **three route tables** (diagram 4b).
6. **Firewall → Logging:** send ALERT to CloudWatch Logs.

### 6b. AWS CLI 🟡

```bash
# List your firewalls. Each one here is costing money 💰
aws network-firewall list-firewalls --region ap-south-1 --query 'Firewalls[].FirewallName' --output text
# Expected: shopfast-prod-inspection   (or an empty line)

# Which AWS managed rule groups can I use?
aws network-firewall list-rule-groups --scope MANAGED --type STATEFUL --region ap-south-1 --query 'RuleGroups[].Name' --output text
# Expected: a list that includes AttackInfrastructureStrictOrder

# Is the firewall ready, and what are its endpoint IDs? (route tables need them)
aws network-firewall describe-firewall --firewall-name shopfast-lab114-fw --region ap-south-1 \
  --query 'FirewallStatus.{Status:Status,Sync:ConfigurationSyncStateSummary,Endpoints:SyncStates}'
# Expected: "Status": "READY", "Sync": "IN_SYNC", and one "EndpointId": "vpce-..." per AZ

# Test a rule file without creating anything
aws network-firewall create-rule-group --rule-group-name try-me --type STATEFUL --capacity 100 \
  --rule-group file://.deny.json --dry-run --region ap-south-1
# Expected: a RuleGroupResponse. A bad rule returns InvalidRequestException with the reason

# What was blocked in the last hour? (GNU date; on macOS use: date -v-1H +%s)
aws logs filter-log-events --region ap-south-1 --log-group-name /aws/vendedlogs/network-firewall/shopfast-lab114-alert \
  --start-time "$(($(date -d '1 hour ago' +%s) * 1000))" --filter-pattern '{ $.event.alert.action = "blocked" }' \
  --query 'events[].message' --output json
# Expected: JSON events with src_ip, tls.sni and alert.signature
```

**Helper scripts** in [code/cli/](code/cli/):

| Script | What it does | AWS account? |
|---|---|---|
| [`egress_sim.py`](code/cli/egress_sim.py) | Runs sample connections through ShopFast's rule order | No |
| [`alert_report.py`](code/cli/alert_report.py) | Turns alert logs into "who, where, which rule" | No (sample data) |
| [`nfw_cost.py`](code/cli/nfw_cost.py) | Compares the three designs | No |
| [`nfw-lab.sh`](code/cli/nfw-lab.sh), [`cleanup.sh`](code/cli/cleanup.sh) | Labs 2 and 3 | Yes, 💰 for `live` |

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) builds ShopFast's **central firewall on the Transit Gateway**: rule groups, strict-order policy, two TGW route tables, logs and an alarm. 💰 ~$865/month at three AZs.

```hcl
resource "aws_networkfirewall_firewall" "this" {
  name                = "shopfast-prod-inspection"
  firewall_policy_arn = aws_networkfirewall_firewall_policy.this.arn
  transit_gateway_id  = var.transit_gateway_id # attached to the TGW: no inspection VPC to build

  dynamic "availability_zone_mapping" { # 💰 one endpoint per AZ
    for_each = var.availability_zone_ids
    content {
      availability_zone_id = availability_zone_mapping.value
    }
  }
  delete_protection = true
}
```

> The `cutover` variable is `false` by default. Build and check first, then move **all** spokes and the egress VPC together in a change window. Billing starts at the first `apply`.

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- **Default deny** for egress. A new dependency needs a pull request to the allow list.
- Keep the list **narrow**. `.amazonaws.com` also matches an attacker's own S3 bucket. Use VPC endpoints with endpoint policies for S3, and list only Regional AWS domains.
- Non-prod can never start a connection to prod or payments.
- Delete, policy-change and AZ-change **protection** on. Only the network pipeline role can edit the policy.
- AWS may use traffic logs from active threat defense for "deep threat inspection" to improve its rules. You can opt out; decide this with your compliance team.

### 📈 Scalability & HA
- One endpoint in **every AZ** you use. If you use one endpoint for three AZs, one AZ failure cuts the internet for all.
- Each AZ's endpoints handle up to **100 Gbps**. AWS scales them; traffic above the limit is dropped.
- Limits per policy: 20 stateful rule groups, 30,000 stateful rules.
- Roll out in **alert mode** first: use alert-only default actions for two weeks, build the allow list from real traffic, then switch to drop.

### 👀 Monitoring & alerts
- **Alarm on a burst of blocks** (100 in 5 minutes): a hacked workload, or a missing domain after a release.
- Watch the CloudWatch metrics `DroppedPackets`, `RejectedPackets` and `StreamExceptionPolicyPackets` in namespace `AWS/NetworkFirewall`.
- **Watch for zero.** If `ReceivedPackets` stops, someone changed a route and traffic is going around the firewall. The metric is only sent when it is not zero, so set the alarm to treat missing data as **breaching**.
- Run a **traffic analysis report** every quarter to find allow-list domains nobody uses.

### 💰 Cost

20 VPCs, 3 AZs, 5,000 GB a month in Mumbai (`python3 nfw_cost.py`):

| Design | Fixed | Traffic | Total/month |
|---|---|---|---|
| **A. One firewall on the TGW** ✅ | $916 | $425 | **$1,341** |
| B. One firewall + an endpoint in each VPC | $7,439 | $325 | $7,764 |
| C. A firewall in every VPC | $17,301 | $325 | **$17,626** |

- Design A includes the firewall's own TGW attachment. The spokes' TGW attachments are extra.
- **NAT discount:** when a public, zonal NAT gateway is in the same path as the firewall, AWS waives NAT hourly and per-GB charges for matching usage. Regional and private NAT gateways don't qualify. Check the pricing page for your design.
- Send S3, DynamoDB and ECR traffic through **VPC endpoints**, not the firewall.
- FLOW logs go to S3, not CloudWatch Logs.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Firewall created, routes not changed | You pay, it inspects **nothing** | Check `ReceivedPackets` > 0 |
| No edge route table on the internet gateway | Replies skip the firewall, connections hang | Route the app subnet's CIDR to the endpoint |
| `HOME_NET` left at the default on a central firewall | Domain rules ignore all spoke VPCs | Set `HOME_NET` to all spoke CIDRs |
| Only some spokes moved to the inspected path | Half-seen connections are dropped | Move spokes that talk to each other together |
| Allow list forgets `.amazonaws.com` or its Regional names | Systems Manager, ECR and CloudWatch stop: you lock yourself out | Allow them, or use VPC endpoints |
| Domain list used for SSH or databases | SNI and Host domain lists see only HTTPS and HTTP | Write Suricata or 5-tuple rules |
| Capacity set to exactly today's need | Can't grow; you must create a new group | Leave 2–3× headroom |
| Trusting SNI alone | Malware writes a friendly name and passes | Resolved IP validation, threat rules, TLS inspection |
| Forgetting a test firewall | 💰 ~$288/month per endpoint | `cleanup.sh`, budget alert |

---

## 9. 🧪 Practice lab

All three exercises are in [labs.md](../labs.md): **Lab 1** simulates the poisoned package offline, **Lab 2** builds a real policy for free, **Lab 3** (💰 ~$0.41/hour) puts it in front of a server and tries to break out. Cleanup is included. Answers: [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **EC2 instances in private subnets may reach only three approved domains. What do you use?** Network Firewall with a stateful domain allow list, and routes through the endpoint. Security groups and NACLs can't match domains.
2. **You put a firewall in an inspection VPC behind a Transit Gateway. Connections between AZs time out at random. Why?** Asymmetric routing: replies reach an endpoint in another AZ. Turn on **appliance mode** on the inspection VPC attachment, or use a TGW-attached firewall.
3. **The central firewall blocks nothing from the spoke VPCs, although the domain list looks right. Why?** `HOME_NET` still has only the inspection VPC's CIDR. Add the spoke CIDRs.
4. **30 VPCs need egress filtering at the lowest cost. Which design?** One firewall attached to the Transit Gateway, one endpoint per AZ, not one firewall per VPC.
5. **WAF or Network Firewall?** WAF reads web requests **coming in** to CloudFront, ALB or API Gateway. Network Firewall checks **all VPC traffic** you route through it, in both directions.

---

## 11. 📝 Cheat sheet

- Rule groups → policy → firewall → endpoints → **route tables**. Miss the last step and nothing is inspected.
- Strict order + default drop + alert. Allow list by domain.
- `HOME_NET` = all your CIDRs on a central firewall.
- Same endpoint for request and reply. Appliance mode.
- 💰 $0.395/hour per endpoint, $0.065/GB, $0.158/hour for an extra VPC endpoint.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next:** [11.4.2 Firewall Manager](../02-firewall-manager/notes.md), which applies these rules to every account.
