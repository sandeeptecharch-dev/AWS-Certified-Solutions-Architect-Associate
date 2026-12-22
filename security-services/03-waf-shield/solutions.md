# 11.3 WAF & Shield: Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Check your answers and understand *why* each one is right |

---

## 🟢 Lab 1: Count then Block

### Part A

1. A security group sees only **IP address, protocol and port**. The attack arrives on an allowed port. The bad text is inside the HTTP request, and only a layer 7 tool like **WAF** reads that.
2. **Count doesn't stop the evaluation.** It records the match and continues. Priority 20 then **blocks** the request.
3. **us-east-1**, with scope `CLOUDFRONT`, wherever your servers are.

### Part B

- **Step 1:** a little above **1,125 WCU**: 25 (IP reputation) + 200 (known bad inputs) + 200 (SQL injection) + 700 (core rule set) + a few for the rate rule. That is under the 1,500 in the basic price.
- **Steps 2 and 3:**

| Request | Count | Block | Rule that stops it |
|---|---|---|---|
| Product page, search for shoes | 200 | **200** | – |
| SQL injection | 200 | 403 | `sql-injection` |
| XSS | 200 | 403 | `core-rule-set` |
| Path traversal `../../etc/passwd` | 200 | 403 | `core-rule-set` |
| Log4Shell header | 200 | 403 | `known-bad-inputs` |
| No User-Agent | 200 | 403 | `core-rule-set` |
| 12 KB body on checkout | 200 | 403 | `core-rule-set` (body over 8 KB) |
| 12 KB photo upload | 200 | 403 😟 | The same rule. A **false positive** |

- **Why start in Count?** The last row. In production that is a real customer. Count shows you the problem before the customer does.
- **Step 4:** the SQL injection request shows the `sql-injection` rule. Sampled requests cover the last 3 hours and are only a sample; the logs have everything.

---

## 🟡 Lab 2: False positive and login flood

### Part A

1. `SizeRestrictions_BODY` on `/api/reviews/photos`. **7 requests from 7 different Indian IPs**, one each, on a path where big bodies are normal. Many different clients doing the same normal thing is the sign of a false positive.
2. `192.0.2.77` (9 login attempts) and `203.0.113.50` (8 SQL injections). Few clients, many requests, attack-like paths. `198.51.100.23` with its Log4Shell and XSS strings is a scanner too.
3. You would also lose XSS, path traversal and SSRF protection on **every** page, to fix **one** rule on **one** path.

### Part B

- **Step 1:** the override is `RuleActionOverrides: SizeRestrictions_BODY → Count`. The rule no longer blocks, but it **still adds its label**. The rule `big-body-outside-uploads` then says: label present **and** path is not the upload path → Block.
- **Step 2:** the photo passes (200). The checkout body is still blocked (403). The hole is exactly as big as needed.
- ⚠️ **Remaining risk:** on the upload path WAF inspects only the first 8 KB. So the app must still check file type and size and scan uploads. You can raise the ALB inspection limit to 64 KB.
- **Step 3:** usually more than 50 pass. WAF estimates the rate every few seconds, so the block starts a little late and ends when the rate falls. Rate rules stop floods; they are not exact quotas.
- **Step 4:** normally `rate-limit-login`. If the report is empty, wait a few minutes and try again.
- **Step 5:** today they pay per web ACL and rule ($16.80). From February 2027 they pay **$7.30 for each of the 30 ALBs** ($220.80). Fixes: remove associations from unused ALBs, put several services behind **one** ALB, or inspect once at CloudFront and lock the ALBs.

---

## 🔴 Lab 3: DDoS game day

### Part A

1. **(a)** SYN flood → **Shield Standard**. **(b)** DNS reflection → **Shield Standard** (CloudFront and ALB don't accept such UDP traffic at all). **(c)** 5,000 slow IPs → the **Anti-DDoS managed rule group**: 20 requests a minute is under any sensible per-IP limit, but the total of 100,000 a minute is far above the baseline. **(d)** one loud IP → a **WAF rate-based rule** on the login path.
2. They create **their own CloudFront distribution** with your ALB as the origin. It uses the same CloudFront IP ranges. Only the secret header (or VPC origins) tells your distribution from theirs.
3. **VPC origins** (no public address) → **prefix list + secret header** → **prefix list only**.

### Part B

- **Step 1:** first `ShopFast lab: hello from the origin`, then `Direct access denied`. A wrong header gets the same 403.
- **Step 2:** with the default action changed first, **every** visitor would get 403 until the rule exists. Same idea in production: 1) CloudFront sends the header, 2) the ALB rule accepts it, 3) only then refuse everything else.
- **Step 3:**

| Finding | Level | Fix |
|---|---|---|
| `shopfast-prod-api`: open, no web ACL | **HIGH** | **Fix first:** it is the checkout API. VPC origins, or prefix list + header |
| `diwali-offers…` distribution without WAF | HIGH | Associate the CLOUDFRONT web ACL |
| `shopfast-partner-api`: public with its own web ACL | MEDIUM | Allow only partner IPs, or move it behind CloudFront |
| `shopfast-staging`: prefix list, no header | LOW | Add the header check |

- **Step 4:** the lab security group allows only your own IP, so it is not open to the world and the audit reports nothing for it. Change that rule to `0.0.0.0/0` in your head: with the web ACL and no header lock it would be MEDIUM, without a web ACL HIGH.
- **Step 5:** compare yours with the runbook in the [Shield notes](02-aws-shield/notes.md#7--in-production-shopfast). Good runbooks name **people**, links and exact commands, and are practised before the sale.
- **Step 6:** sample answer:

> *Shield Advanced would add about $4,100 a month, $49,300 for the 1-year commitment. Saving on attack-related AWS charges alone needs 5–6 big attacks a year, so it does not pay back that way. But one 23-minute outage during a sale costs us more than the whole year. We also get AWS's response team at 3 AM. Recommendation: **yes** for ShopFast production, bought once for the organization. **No** for the student portal: free Shield Standard, WAF and an origin lock are enough.*

---

**Revision:** [cheatsheet.md](cheatsheet.md)
