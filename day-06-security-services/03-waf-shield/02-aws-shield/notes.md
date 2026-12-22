# 11.3.2 AWS Shield: the traffic police outside the gate

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [11.3.1 AWS WAF](../01-aws-waf/notes.md); what an IP packet and a TCP connection are; [2.5 internet gateway](../../../02-vpc-networking/05-internet-gateway/notes.md) |
| **Estimated cost** | **Shield Standard: free, always on.** 💰 **Shield Advanced: $3,000 per month per organization with a 1-YEAR commitment**, plus data transfer fees ($0.025/GB CloudFront, $0.05/GB ALB and Elastic IP, first 100 TB). The lab uses only the free parts |
| **Learning outcomes** | Explain DDoS at layers 3, 4 and 7; know what Shield Standard already does for you; build a DDoS-resilient edge; close the origin back door; decide with numbers whether Shield Advanced is worth it; run a DDoS runbook |

> 🛑 **Never click "Subscribe to Shield Advanced" to try it out**, and never run `aws shield create-subscription` in a lab. It is a **$36,000 per year** purchase. Nothing in this lesson subscribes you.
>
> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, Python helpers on sample data, and a dry run of the lab scripts against a local AWS mock). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> Same Diwali night, 9:10 PM. ShopFast had just added WAF to CloudFront and the site was back.
> Then it went down **again**. The attackers had found the **load balancer's own DNS name** in an old mobile app build. They skipped CloudFront, skipped WAF, and sent the flood **straight to the ALB**.
> ECS scaled from 12 to 90 tasks trying to keep up. The database did not scale with it.

The lock on the front door was perfect. **The back door was open.**

---

## 2. 🧠 Simple analogy

**DDoS (Distributed Denial of Service)** = 10,000 fake vehicles fill the road to our society. Nobody breaks in, but no resident can get home.

| On the road | AWS |
|---|---|
| **Traffic police** on every public road, paid by the city, always there | **Shield Standard** (free, automatic) |
| A **private emergency squad**: watches *your* road, answers at 3 AM, and pays the damage bill | **Shield Advanced** (paid) |
| The officer who checks each visitor at the gate | **AWS WAF** |
| Many highways around the city, so no single road jams | **CloudFront + Route 53** edge locations |
| The unmarked **service gate** at the back | Your ALB's public DNS name or IP |
| The emergency plan on the guard room wall | **DDoS runbook** |

---

## 3. 🔍 Concept explained

### 🟢 Basic: the three kinds of flood

| Layer | Attack | What it exhausts | Who stops it |
|---|---|---|---|
| **3 (network)** | **UDP reflection**: small fake questions to open DNS/NTP servers, giant answers sent to you | Bandwidth | **Shield Standard** |
| **4 (transport)** | **SYN flood**: starts millions of TCP connections, never finishes them | Connection tables | **Shield Standard** |
| **7 (application)** | **HTTP request flood**: real-looking `GET /search?q=xyz` | App servers, database, your wallet | **WAF** (rate limits + Anti-DDoS rule group) |

- **Shield Standard** is on for every AWS customer. No setup, no bill. It protects against common layer 3 and 4 attacks.
- **CloudFront and Route 53** get the strongest version: every packet passes an **inline** filter, always, with or without Shield Advanced.
- CloudFront and ALB only pass on **complete, valid HTTP requests**. A UDP or SYN flood dies there.
- Shield Standard **does not stop layer 7 floods**. That is WAF's job.

### 🟡 Intermediate: build an edge that is hard to flood

1. **CloudFront in front of everything**, including the API. Cached pages never reach your servers.
2. **Close the back door (origin lock).** Best first:

| Option | How | Strength |
|---|---|---|
| **CloudFront VPC origins** | The ALB is **internal**, in private subnets. It has no public address | 🥇 Best. Nothing to find |
| **Prefix list + secret header** | Security group allows only `com.amazonaws.global.cloudfront.origin-facing`; the ALB answers only when `X-Origin-Verify` is right | 🥈 Good for ALBs that must stay public |
| **Prefix list only** | Security group only | ⚠️ Any CloudFront customer can still reach you with *their* distribution |
| **Hoping nobody finds the DNS name** | – | ❌ They will |

3. **Cache smartly:** leave random query strings out of the cache key, or attackers bypass the cache with `?x=1`, `?x=2`…
4. **WAF:** rate limits + the **Anti-DDoS managed rule group** (`AWSManagedRulesAntiDDoSRuleSet`, 50 WCU).
   - It learns your normal traffic and acts within seconds when a flood starts.
   - It gives suspicious browsers a **silent challenge** and **blocks** high-suspicion requests.
   - Only `GET` requests can be challenged. Exempt `/api/` for mobile apps.
   - 💰 Until 31 Jan 2027: $20/month + $0.15 per million. Then included in WAF. Included with Shield Advanced.
5. **Scale, with a ceiling:** Auto Scaling absorbs a wave, but set a sensible **maximum**, or the attack becomes a bill.

### 🔴 Advanced: what $3,000 a month buys

**Shield Advanced** protects **CloudFront, Route 53, ALB/CLB, Elastic IPs (EC2, NLB) and Global Accelerator**:

- **Earlier detection:** for regional resources it starts mitigating at **half** of the capacity where Standard acts, and it watches each protected resource.
- **Shield Response Team (SRT):** AWS DDoS experts, 24×7. ⚠️ Needs **Business or Enterprise Support**.
- **Proactive engagement:** the SRT calls **you** when a protected resource becomes unhealthy during an attack. Needs a Route 53 **health check** on the resource.
- **Health-based detection:** health checks make detection faster and cut false alarms.
- **Cost protection:** credits for scaling and data transfer caused by an attack. You must **ask** for them through Support.
- **WAF included** for protected resources: web ACLs, rules, basic requests up to **50 billion a month**, and the Anti-DDoS group. Not included: Bot Control, Fraud Control, CAPTCHA, more than 1,500 WCU.
- **Visibility:** `DDoSDetected` metrics, attack reports, and since May 2026 **attack flow logs** (packet details every 5 minutes during an attack).
- **Protection groups:** treat many resources as one application.
- **Firewall Manager** Shield policies protect new accounts and resources automatically.

**Change to know (2026–27):** Shield Advanced is replacing its old "automatic application layer mitigation" (150 WCU) with the WAF **Anti-DDoS rule group** (50 WCU). Automatic upgrades began on 25 Oct 2026. The old feature loses updates and priority support on **29 Jan 2027**. In Terraform, remove `aws_shield_application_layer_automatic_response` and add the rule group to the web ACL.

**Network security director** (part of Shield, in **preview**): analyses your network setup and suggests fixes. It is separate from Shield Advanced.

---

## 4. 🗺️ Architecture diagram

```mermaid
flowchart LR
  BOT["Botnet"] -->|"UDP / SYN flood"| SH
  BOT -->|"HTTP flood"| SH
  BOT -.->|"direct to ALB DNS name"| X{{"403 or no route"}}
  U["Shoppers"] --> SH
  subgraph EDGE["AWS edge"]
    SH["Shield Standard<br/>drops L3/L4 floods (free)"] --> WAF["WAF: rate limits +<br/>Anti-DDoS group (L7)"]
    WAF --> CF["CloudFront cache"]
  end
  CF -->|"HTTPS + X-Origin-Verify"| ALB["ALB<br/>SG: CloudFront prefix list only"]
  X -.- ALB
  ALB --> ECS["ECS tasks<br/>max 60"] --> DB[("Aurora")]
  CW["CloudWatch alarms"] --> OC["On-call + runbook"]
  ALB -.-> CW
  WAF -.-> CW
```

> WAF checks every request **before** CloudFront looks in its cache, so cached pages are protected (and billed as WAF requests) too.

---

## 5. ⚖️ When to use / when NOT to use

| | Shield Standard | WAF + Anti-DDoS group | Shield Advanced |
|---|---|---|---|
| Layers | 3, 4 | 7 | 3, 4 and 7 |
| Price | Free | From 1 Feb 2027 ~$7.30/resource + $0.60/M | $3,000/month + data fees, 1 year |
| Setup | None | Web ACL | Subscribe, protect each resource, health checks |
| Human help | – | – | SRT 24×7 (with Business/Enterprise Support) |
| Bill protection | – | – | ✅ credits on request |
| **Use when** | Always | Every public web app | Downtime costs far more than $50,000 a year, or you are a known target |
| **Don't use when** | – | Non-HTTP apps | Small sites, labs, "just to be safe" |

**Quick decision for students and exams**

- "DDoS protection at **no extra cost**" → **Shield Standard**.
- "**24×7 expert team**", "**cost protection** during an attack" → **Shield Advanced**.
- "HTTP flood", "limit requests per IP" → **WAF rate-based rule**.
- "Protect non-HTTP (UDP game server) on Elastic IPs" → **Shield Advanced** (with NLB or Global Accelerator).

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **WAF & Shield → Shield → Overview:** see DDoS events across AWS and your account. Look only. **Do not subscribe.**
2. **CloudFront → your distribution → Origins → Edit → Add custom header:** `X-Origin-Verify` = a long random value.
3. **EC2 → Load balancers → listener 443 → Rules:** add *HTTP header X-Origin-Verify is <value>* → forward. Set the **default** rule to *fixed response 403*.
4. **EC2 → Security groups → ALB group:** delete `0.0.0.0/0`. Add HTTPS from the prefix list `com.amazonaws.global.cloudfront.origin-facing`.

### 6b. AWS CLI 🟡

```bash
# Do we pay for Shield Advanced? (The Shield API lives in us-east-1)
aws shield get-subscription-state --region us-east-1
# Expected: {"SubscriptionState": "INACTIVE"}   = Shield Standard only

# DDoS events on my resources in the last year (free, no subscription needed)
aws shield describe-attack-statistics --region us-east-1
# Expected: TimeRange + DataItems; an AttackCount of 0 for a quiet account

# Find CloudFront's origin-facing prefix list
aws ec2 describe-managed-prefix-lists --region ap-south-1 \
  --filters Name=prefix-list-name,Values=com.amazonaws.global.cloudfront.origin-facing \
  --query 'PrefixLists[0].PrefixListId' --output text
# Expected: pl-0123456789abcdef0  (the ID is different in each Region)

# Let ONLY CloudFront reach the ALB (then delete the 0.0.0.0/0 rule)
aws ec2 authorize-security-group-ingress --region ap-south-1 --group-id <ALB_SG_ID> \
  --ip-permissions 'IpProtocol=tcp,FromPort=443,ToPort=443,PrefixListIds=[{PrefixListId=<PREFIX_LIST_ID>}]'
# Expected: "Return": true

# Prove the back door is closed
curl -s -o /dev/null -w '%{http_code}\n' -m 5 https://<ALB_DNS_NAME>/ -k
# Expected: 000 (timeout: the security group drops it) or 403 (the header check refuses it)
```

Scripts in [code/cli/](code/cli/):

| File | What it does |
|---|---|
| `origin-lock.sh lock\|unlock` | Lab 3: the lab ALB answers 403 unless the secret header is there |
| `shield-status.sh` | Read-only: subscription state, attack statistics, public load balancers |
| `edge_audit.py` | Finds distributions without WAF and ALBs with an open back door. Try: `python3 edge_audit.py --sample sample-edge.json` |
| `shield_decision.py` | What Shield Advanced would really add to your bill |

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) has two parts. **Part A** ($0.40/month) locks the origin and adds alarms. **Part B** creates Shield Advanced protections, a health check and SRT contacts, **only** if you already have the subscription. There is deliberately no `aws_shield_subscription` resource.

```hcl
resource "aws_vpc_security_group_ingress_rule" "from_cloudfront" {
  security_group_id = var.alb_security_group_id
  prefix_list_id    = data.aws_ec2_managed_prefix_list.cloudfront.id # counts as 55 rules!
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- One public door: CloudFront. New services use **VPC origins** with internal ALBs. The old public ALB has the prefix list **and** the header.
- The header value lives in Secrets Manager ([11.1.3](../../01-data-security-acm-kms-secrets/03-secrets-manager/notes.md)) and is rotated every 90 days with **two valid values** during the change.
- `edge_audit.py` runs weekly and opens a ticket for any new hole.

### 📈 Scalability & HA
- CloudFront takes the first hit across hundreds of edge locations. The cache hit ratio on product pages is over 90%.
- ECS maximum is 60 tasks: enough for Diwali, not enough to bankrupt us. Aurora sits behind ElastiCache.
- Before a big sale: raise the WAF requests-per-second quota and warn AWS Support.

### 👀 Monitoring & alerts
- ALB: `RequestCountPerTarget`, p95 `TargetResponseTime`, `HTTPCode_ELB_5XX_Count`.
- WAF: `BlockedRequests` per rule, and `DDoSAttackRequests` in `AWS/WAFV2` when the Anti-DDoS group is on.
- Shield Advanced only: `DDoSDetected` in `AWS/DDoSProtection`. ⚠️ For CloudFront and Route 53, look in **us-east-1**.

**The DDoS runbook (first 15 minutes)**

| Minute | Do | Why |
|---|---|---|
| 0–2 | Is it an attack or a very good sale? Compare orders per minute with requests per minute | Don't block customers |
| 2–5 | WAF logs: top paths, IPs, countries, user agents | Find the pattern |
| 5–8 | Tighten the rate limit on the attacked path; add IPs to the block list | Quick relief |
| 8–10 | Set the Anti-DDoS group from Count to active, or raise its sensitivity | Catches spread-out botnets |
| 10–12 | Check the ALB for traffic that did **not** come through CloudFront | Back door? |
| 12–15 | Open a Support case (SRT with Shield Advanced). Update the status page | Get help, keep trust |
| After | Save logs, write the timeline, request cost credits (Advanced) | Learn, recover money |

### 💰 Cost

ShopFast's estimate for Shield Advanced (60 TB/month from CloudFront, 4 TB from ALBs):

| Line | Per month |
|---|---|
| Subscription | $3,000.00 |
| CloudFront data transfer fee | $1,536.00 |
| ALB data transfer fee | $204.80 |
| WAF bill now included | −$634.00 |
| **Net extra** | **$4,106.80** (about $49,300 for the year) |

**ShopFast's decision:** 23 minutes of Diwali downtime cost far more than one year of Shield Advanced, so they subscribed **once for the whole organization**. The student portal team next door did not: free Standard + WAF is right for them.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Subscribing to Shield Advanced "to test" | $36,000 commitment | Use this lesson's free parts |
| Protecting CloudFront but leaving the ALB public | Attack skips every defence | VPC origins, or prefix list + header |
| Prefix list without a header check | Attackers use their own CloudFront distribution | Add the secret header |
| Prefix list added to a busy security group | It counts as **55 rules** of the default 60 | Use a dedicated security group or raise the quota |
| Subscribing, then not adding **protections** | You pay but nothing is protected | Protect each resource (Firewall Manager does it for you) |
| Shield Advanced without Business/Enterprise Support | You can't use the SRT | Check the support plan first |
| Auto Scaling without a maximum | The attack turns into a bill | Set a maximum and a budget alert |
| Running your own "DDoS test" | It breaks AWS policy | Only pre-approved AWS partners may simulate DDoS, on Shield Advanced protected resources |
| Waiting for cost credits to appear | Nothing comes | Request them through AWS Support |

---

## 9. 🧪 Practice lab

[Lab 3 (Real-world)](../labs.md#-lab-3-real-world-ddos-game-day-close-the-back-door): attack the origin directly, lock it, audit a messy edge, and make the Shield Advanced decision with numbers.

---

## 10. 🎤 Interview & certification questions

1. **A startup on CloudFront and ALB asks what DDoS protection it has today, for free.** Shield Standard: automatic protection against common layer 3 and 4 attacks. HTTP floods still need WAF.
2. **A gaming company needs 24×7 DDoS experts and wants to avoid paying for attack-driven scaling.** Shield Advanced: SRT (with Business/Enterprise Support) and cost protection.
3. **CloudFront has WAF, yet the ALB is flooded. What happened, and what is the best fix?** The attacker calls the ALB directly. Make the ALB internal with **CloudFront VPC origins**, or restrict it to the CloudFront prefix list and check a secret header.
4. **Thousands of IPs each send only a few requests per minute. The per-IP rate limit doesn't trigger.** Use the **Anti-DDoS managed rule group**, which compares traffic with a learned baseline, and Challenge. A per-IP limit can't see a spread-out botnet.
5. **20 accounts need Shield Advanced. How many subscriptions do you pay for?** One $3,000 monthly fee per organization (consolidated billing). Roll out protections with **Firewall Manager**.

---

## 11. 📝 Cheat sheet

- Standard = free, automatic, L3/L4. Advanced = $3,000/month, 1 year, SRT, cost protection, WAF included.
- L7 floods = **WAF** rate limits + Anti-DDoS group (50 WCU).
- Origin lock: VPC origins 🥇, prefix list + header 🥈. The prefix list counts as 55 rules.
- Advanced protects CloudFront, Route 53, ELB, Elastic IP, Global Accelerator.
- `DDoSDetected` → `AWS/DDoSProtection`; us-east-1 for CloudFront and Route 53.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next topic:** [11.4 Network Firewall and Firewall Manager](../../04-network-firewall-firewall-manager/README.md): filter *all* traffic inside the VPC, and apply today's rules to every account at once.
