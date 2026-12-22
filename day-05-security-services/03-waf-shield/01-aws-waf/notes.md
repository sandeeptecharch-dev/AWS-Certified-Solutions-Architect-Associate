# 11.3.1 AWS WAF: the security officer who reads every visitor's form before opening the gate

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [Topic README](../README.md); what an HTTP request is (method, path, headers, body); [2.7 security groups](../../../02-vpc-networking/07-sg-nacl-flow-logs/README.md); basic idea of an ALB and CloudFront |
| **Estimated cost** | 💰 **Until 31 Jan 2027:** $5/month per web ACL + $1/month per rule or rule group + $0.60 per million requests. **From 1 Feb 2027:** $0.01/hour per protected resource (~$7.30/month) + $0.60 per million requests, rules included. No free tier for WAF itself. Lab: **about $0.05 per hour** (mostly the ALB) |
| **Learning outcomes** | Explain web ACLs, rules, WCUs and labels; put WAF in front of CloudFront or an ALB; roll out rules in Count mode without hurting customers; stop SQL injection, bad bots and login floods; read WAF logs; control the bill |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, Python helpers on sample data, and a dry run of the lab scripts against a local AWS mock). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> Sunday, 8 November 2026, 8:04 PM. ShopFast's Diwali sale is four minutes old.
> A script tries **40,000 stolen email + password pairs** on `/api/login`. Another one asks `/search?q=<random text>` so fast that no page can be cached. Aurora hits 100% CPU and **checkout is down for 23 minutes**.
> Every one of those requests was valid HTTPS on port 443. The security group did its job perfectly and **let them all in**.

A security group reads the envelope (IP and port). **AWS WAF reads the letter inside.**

---

## 2. 🧠 Simple analogy

WAF is the **security officer at the society's main gate**, sitting with a rulebook.

| At the gate | AWS WAF |
|---|---|
| The officer's **rulebook** | **Web ACL** (web access control list) |
| One line in the book: "no visitors with fake ID" | **Rule** |
| A ready-made rulebook bought from a security company | **Managed rule group** |
| "Max 10 deliveries per hour from one shop" | **Rate-based rule** |
| First-day guard: "only note it down, don't stop anyone" | **Count** action |
| "Stop!" / "Solve this puzzle" / quietly checking the visitor is human | **Block** / **CAPTCHA** / **Challenge** |
| A coloured sticker on the visitor: "carrying a big bag" | **Label**, which a later rule can read |
| The visitor register | **WAF logs** |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **AWS WAF (Web Application Firewall)** inspects **HTTP/HTTPS requests** (layer 7, the application layer) and decides: allow, block, count, CAPTCHA or challenge.
- You attach a **web ACL** to a **resource**: CloudFront, Application Load Balancer (ALB), API Gateway REST API, AppSync, Cognito user pool, App Runner and others. The console now also calls a web ACL a **protection pack**.
- You **can't** attach it to an EC2 instance or a Network Load Balancer.
- **Two scopes:**

| Scope | Protects | Where you create it |
|---|---|---|
| `CLOUDFRONT` | CloudFront distributions | Always **us-east-1** |
| `REGIONAL` | ALB, API Gateway, Cognito, AppSync… | The resource's own Region (`ap-south-1`) |

- **Rules run in priority order**, lowest number first. The first **terminating** action (Allow or Block) ends the check. If nothing matches, the **default action** decides (normally Allow).
- Common attacks it stops:
  - **SQL injection (SQLi):** database commands hidden in a form field or URL.
  - **Cross-site scripting (XSS):** JavaScript hidden in input so it runs in another user's browser.
  - **Credential stuffing:** trying passwords stolen from other sites.

### 🟡 Intermediate

- **AWS managed rule groups** (AWS updates them for you):

| Rule group | Stops | WCU |
|---|---|---|
| `AWSManagedRulesCommonRuleSet` (core rule set, CRS) | XSS, path traversal, missing User-Agent, oversized parts | 700 |
| `AWSManagedRulesKnownBadInputsRuleSet` | Log4Shell, Spring and React RCE patterns | 200 |
| `AWSManagedRulesSQLiRuleSet` | SQL injection | 200 |
| `AWSManagedRulesAmazonIpReputationList` | IPs Amazon knows are bad | 25 |
| `AWSManagedRulesAnonymousIpList` | VPN, Tor, hosting providers (real users may use VPNs!) | 50 |
| `AWSManagedRulesAntiDDoSRuleSet` | HTTP floods, see [11.3.2](../02-aws-shield/notes.md) | 50 |
| `AWSManagedRulesBotControlRuleSet` | Bots: common and targeted level | 50 |

- **WCU (web ACL capacity unit):** how much work a rule is. Hard maximum **5,000** per web ACL. The basic price includes **1,500** (2,500 from 1 Feb 2027).
- **Rate-based rule:** counts requests per IP (or per header, cookie, country…) over **1, 2, 5 or 10 minutes**. Lowest limit: 10. It reacts within seconds to a minute, not on the exact request number.
- **Count mode first.** A rule in Count only records matches. Run new rules in Count for 1–2 weeks, read the logs, then switch to Block.
- **Labels:** a rule can add a label (`awswaf:managed:aws:core-rule-set:SizeRestrictions_Body`). A later rule can combine it with other conditions. This is how you fix a **false positive** without switching off the whole group.

**Second ShopFast story: the false positive.** The team turned on the core rule set in **Block** on a Friday, without Count. One of its rules blocks any request body over **8 KB**. Every customer who uploaded a review photo got **403 Forbidden**: 14,200 failed uploads before Monday. The label fix is in section 6.

### 🔴 Advanced

- **Body inspection limit:** WAF reads only the first part of the body. ALB: **8 KB by default, up to 64 KB** (raised in Nov 2026). CloudFront and API Gateway: 16 KB by default, up to 64 KB. AppSync: fixed 8 KB. Decide what happens to bigger bodies (**oversize handling**).
- **Scope-down statement:** makes a rule or managed group look only at some requests ("only `/search`"). Fewer false positives, and less money for premium groups.
- **Bot Control:** *common* level finds bots that say who they are. *Targeted* level finds bots that pretend to be Chrome, using browser checks and machine learning. Verified bots (such as Google's crawler) pass, with one exception: the `CategoryAI` rule blocks **AI bots, verified or not**, by default.
- **Fraud Control:** ATP (account takeover prevention) checks logins against stolen-password lists. ACFP does the same job for fake sign-ups.
- **New in Nov 2026:** an **API Security** group (broken authorization, credential stuffing, API scanning) and an **AI Security** group. Both are **premium**: $5 per million requests on top of the base fee.
- **Challenge and CAPTCHA** need a browser that runs JavaScript. Mobile apps and API clients fail them unless they use the WAF SDK, so exempt `/api/`.
- **Priority matters for cost:** cheap rules that block a lot come first, premium groups last. Exception: put the **Anti-DDoS group near the top**.
- **Forwarded IP:** an ALB behind CloudFront sees CloudFront's IP, not the shopper's. Rate-limit at CloudFront, or tell the ALB's rule to use the `X-Forwarded-For` header. Trust that header only if nobody can reach the ALB directly.
- **Manage many accounts** with AWS Firewall Manager (next lesson).

---

## 4. 🗺️ Architecture diagram

```mermaid
flowchart LR
  U["Shoppers"] --> CF
  A["Attackers and bots"] --> CF
  subgraph EDGE["AWS edge (us-east-1 scope)"]
    CF["CloudFront<br/>www.shopfast.example"] --- W1["Web ACL: shopfast-prod-edge<br/>rules + rate limits"]
  end
  subgraph MUM["ap-south-1"]
    ALB["ALB<br/>only accepts CloudFront"] --> ECS["ECS / EKS services"]
    ECS --> DB[("Aurora orders")]
    P["Partner ALB<br/>(no CloudFront)"] --- W2["REGIONAL web ACL"]
    P --> ECS
  end
  CF -->|"clean requests only"| ALB
  W1 -.->|"403 / 429 / challenge"| A
  W1 --> L["Logs: aws-waf-logs-*<br/>alarms → SNS"]
```

**How one request walks through the rulebook:**

```
 POST /api/login from 192.0.2.77
   0  block-list ............ not listed      → next
  10  anti-ddos ............. no attack now   → next
  20  ip-reputation ......... unknown IP      → next
  30  rate-limit-login ...... 101st in 5 min  → BLOCK (429)   ✋ stops here
  31  rate-limit-all          ┐
  40  known-bad-inputs        │
  50  sql-injection           ├ never evaluated
  60  core-rule-set           │
  61  big-body-outside-uploads┘
      default action: ALLOW
```

---

## 5. ⚖️ When to use / when NOT to use

| You need to… | Use | Not this |
|---|---|---|
| Block SQLi, XSS, bad bots, login floods | **AWS WAF** | Security groups (they can't read HTTP) |
| Allow only some IPs or ports to a server | **Security group** ([2.7](../../../02-vpc-networking/07-sg-nacl-flow-logs/README.md)) | WAF |
| Survive SYN floods and UDP reflection (layers 3 and 4) | **AWS Shield** ([11.3.2](../02-aws-shield/notes.md)) | WAF |
| Filter all VPC traffic, domains, any protocol | **AWS Network Firewall** (next lesson) | WAF (HTTP only, only on supported resources) |
| Protect an NLB or EC2 instance from web attacks | Put **CloudFront or an ALB** in front, then WAF | WAF directly (not supported) |
| Limit each paying API customer to a quota | **API Gateway usage plans** | WAF rate rules (they are approximate) |
| Fix a SQL injection bug | **Fix the code** (parameterized queries); WAF buys you time | WAF as the only defence |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **WAF & Shield → Protection packs (web ACLs) → Create.** Region: *Asia Pacific (Mumbai)* for an ALB, *Global (CloudFront)* for a distribution.
2. Add your ALB as the protected resource.
3. **Add rules → AWS managed rule groups:** Amazon IP reputation, Known bad inputs, SQL database, Core rule set. Set each to **Count**.
4. **Add rules → Rate-based rule:** limit 100 per 5 minutes, scope-down: URI path starts with `/api/login`.
5. Default action **Allow**. Turn on **logging** to a CloudWatch log group named `aws-waf-logs-…`.
6. After 1–2 weeks, read the logs and switch the groups from Count to Block, one at a time.

### 6b. AWS CLI 🟡

```bash
# Which AWS managed rule groups can I use?
aws wafv2 list-available-managed-rule-groups --scope REGIONAL --region ap-south-1 \
  --query 'ManagedRuleGroups[?VendorName==`AWS`].Name'
# Expected: a list that includes "AWSManagedRulesCommonRuleSet", "AWSManagedRulesSQLiRuleSet", ...

# Which rules are inside the core rule set, and what does it weigh?
aws wafv2 describe-managed-rule-group --scope REGIONAL --region ap-south-1 --vendor-name AWS \
  --name AWSManagedRulesCommonRuleSet --query '[Capacity, Rules[].Name]'
# Expected: 700, then "NoUserAgent_HEADER", "SizeRestrictions_BODY", ...

# How many WCU do my rules need? (rules.py builds the lab rules; the flag lets us send plain text)
python3 rules.py --mode count > rules.json
aws wafv2 check-capacity --scope REGIONAL --region ap-south-1 --rules file://rules.json \
  --cli-binary-format raw-in-base64-out --query Capacity
# Expected: a number a little above 1125 (25 + 200 + 200 + 700 + the rate rule)

# Protect an ALB (for CloudFront you set WebACLId on the distribution instead)
aws wafv2 associate-web-acl --region ap-south-1 --web-acl-arn <WEB_ACL_ARN> --resource-arn <ALB_ARN>
# Expected: no output = success

# Which web ACL protects this ALB?
aws wafv2 get-web-acl-for-resource --region ap-south-1 --resource-arn <ALB_ARN> --query 'WebACL.Name'
# Expected: "shopfast-lab113"

# Which IPs is the rate rule blocking right now?
aws wafv2 get-rate-based-statement-managed-keys --region ap-south-1 --scope REGIONAL \
  --web-acl-name shopfast-lab113 --web-acl-id <WEB_ACL_ID> --rule-name rate-limit-login
# Expected: {"ManagedKeysIPV4": {"IPAddressVersion": "IPV4", "Addresses": ["192.0.2.77/32"]}, ...}
```

**The false-positive fix in two moves** (built by `rules.py --fix-uploads`):

```
1. core-rule-set:  override SizeRestrictions_BODY → Count   (it still adds its label)
2. next rule:      label = SizeRestrictions_Body  AND  path does NOT start with /api/reviews/photos  → Block
```

**CloudWatch Logs Insights** on the WAF log group:

```sql
-- 1. Which rules block the most, on which paths?
filter action = "BLOCK"
| stats count(*) as blocked by terminatingRuleId, httpRequest.uri
| sort blocked desc | limit 20

-- 2. Top attacking IPs
filter action = "BLOCK"
| stats count(*) as requests by httpRequest.clientIp, httpRequest.country
| sort requests desc | limit 20
```

Scripts in [code/cli/](code/cli/):

| File | What it does |
|---|---|
| `waf-lab.sh`, `cleanup.sh` | Build and delete the lab (VPC, ALB, web ACL, logs) |
| `waf-mode.sh count\|block [--fix-uploads]` | Switch the lab web ACL between modes |
| `attack-sim.sh [login]` | Harmless test requests to your own lab ALB |
| `waf_log_report.py` | What was blocked, by which rule, and likely false positives. Try: `python3 waf_log_report.py sample-waf-logs.jsonl` |
| `waf_cost.py` | Monthly bill under today's prices and the February 2027 prices |

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) builds the production web ACL for CloudFront **or** an ALB: IP block list, optional Anti-DDoS and Bot Control, two rate limits, four managed groups, the photo-upload fix, logs without cookies and tokens, and an alarm. One switch moves everything from Count to Block:

```hcl
dynamic "count" {
  for_each = var.enforce ? [] : [1] # false = watch only, true = block
  content {}
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- Web ACL on **every** public door: CloudFront distributions and the partner ALB. The main ALB accepts **only CloudFront** ([11.3.2](../02-aws-shield/notes.md)).
- Login has a strict rate limit; the app adds MFA and account lockout. WAF is one layer, not the only one.
- Logs **redact** the `authorization` and `cookie` headers, so tokens never land in a log group.
- Only the pipeline role may change web ACLs. CloudTrail records each `UpdateWebACL` call.

### 📈 Scalability & HA
- WAF is managed and runs with CloudFront or the ALB. There is no server to size or patch.
- Default quota: **100,000 requests per second per web ACL**. Ask for more **before** the Diwali sale.
- **Mobile networks put many people behind one IP address** (carrier-grade NAT). ShopFast measured its busiest real IP first, then set the site-wide limit at 2,000 per 5 minutes.

### 👀 Monitoring & alerts
- CloudWatch metrics `BlockedRequests`, `AllowedRequests`, `CountedRequests` in `AWS/WAFV2`, per rule.
- Alarm on a **jump in blocked requests**. It means an attack, or a bad rule hurting customers. Check which one.
- The console's **security analytics dashboard** (Nov 2026) shows 21 days of traffic for free.
- WAF logs can go to **CloudWatch Logs, S3 or Amazon Data Firehose**. The name must start with `aws-waf-logs-`.

### 💰 Cost

ShopFast's main web ACL: 1 distribution, 9 rules and groups including Anti-DDoS, 800 million requests a month.

| | Until 31 Jan 2027 | From 1 Feb 2027 |
|---|---|---|
| Web ACL + rules | $5 + $9 | included |
| Protected resource | – | $7.30 |
| Requests (800 M × $0.60) | $480 | $480 |
| Anti-DDoS group | $20 + $120 | included |
| **Total per month** | **$634** | **$487.30** |

- **Who pays more in February?** Teams with many quiet resources. AWS's own example: 1 web ACL on **30 small ALBs** goes from $16.80 to **$220.80** a month. Count your associations now.
- A request that passes a web ACL at CloudFront **and** one at the ALB is **billed twice**. Lock the ALB to CloudFront and inspect once.
- Premium groups (Bot Control targeted, Fraud Control, API Security, AI Security): scope them to login and checkout.
- Small site? CloudFront **flat-rate plans** include WAF: Free $0 (1 M requests, 5 rules), Pro $15, Business $200.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Straight to Block, no Count phase | Real customers get 403 | Count 1–2 weeks → read logs → Block one group at a time |
| CloudFront web ACL created in ap-south-1 | It never appears in the CloudFront console | `CLOUDFRONT` scope lives in **us-east-1** |
| Core rule set blocks uploads over 8 KB | Photo and file uploads fail | Override to Count + label rule |
| WAF on CloudFront, but the ALB is public | Attackers call the ALB directly | Lock the origin ([11.3.2](../02-aws-shield/notes.md)) |
| Rate limit per IP on the ALB behind CloudFront | You block CloudFront itself | Rate-limit at CloudFront or use the forwarded IP |
| Rate limit too low | A whole mobile network is blocked | Measure your busiest real IP first |
| Expecting an exact rate limit | "My limit is 100 but 130 passed" | It is an estimate, checked every few seconds. Use API Gateway for quotas |
| `SearchString` fails or never matches from AWS CLI v2 | CLI v2 expects base64 | `--cli-binary-format raw-in-base64-out` |
| Log group with any other name | Logging can't be enabled | Name must start with `aws-waf-logs-` |
| Bot Control blocks AI crawlers you wanted | You vanish from AI search answers | Override `CategoryAI` to Count, decide per bot |

---

## 9. 🧪 Practice lab

- [Lab 1 (Easy)](../labs.md#-lab-1-easy-the-guards-first-day-count-then-block): build a small ALB with a web ACL, attack it, and watch Count turn into Block.
- [Lab 2 (Medium)](../labs.md#-lab-2-medium-fix-a-false-positive-stop-a-login-flood): find and fix the photo-upload false positive, then stop a login flood.

---

## 10. 🎤 Interview & certification questions

1. **A shop behind an ALB gets SQL injection attempts from changing IPs. Least effort?** Attach a web ACL with the AWS managed **SQLi** and core rule groups to the ALB. NACLs and security groups can't inspect HTTP, and IP blocking fails when the IPs change.
2. **How do you add WAF rules without blocking real users?** Deploy in **Count**, analyse logs and sampled requests, fix false positives with overrides, labels or scope-down statements, then switch to Block.
3. **Customers behind one office IP are blocked by a rate-based rule at the ALB, which sits behind CloudFront. Why?** The ALB sees **CloudFront's** IPs, so many users share one counter. Use the forwarded IP header or move the rule to CloudFront.
4. **You must block traffic from one country, except your own test IPs.** An IP-set **Allow** rule with a lower priority number, then a **geo match** Block rule. The first terminating match wins.
5. **50 accounts must all have the same WAF baseline, including new accounts.** **AWS Firewall Manager** with AWS Organizations.

---

## 11. 📝 Cheat sheet

- WAF = layer 7 (HTTP). Attach to CloudFront, ALB, API Gateway, Cognito, AppSync. Not to NLB or EC2.
- CloudFront scope = **us-east-1**. Lowest priority number first. Default action Allow.
- Count → read logs → Block. Fix false positives with **override + label**.
- 5,000 WCU maximum; 1,500 in the basic price (2,500 from Feb 2027). Rate rule: 1/2/5/10 minutes, minimum 10.
- Logs: name starts with `aws-waf-logs-`. Redact tokens.
- Prices change on **1 Feb 2027**: run `waf_cost.py`.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [11.3.2 AWS Shield](../02-aws-shield/notes.md): the traffic police who keep a crowd of fake vehicles from blocking the road to our gate.
