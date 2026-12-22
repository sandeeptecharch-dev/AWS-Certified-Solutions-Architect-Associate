# 11.3 WAF & Shield: Cheat sheet

| | |
|---|---|
| **Level** | Quick revision (all levels) |
| **Prerequisites** | Both concept notes |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Recall both services, their limits, prices, CLI commands and exam cues in 5 minutes |

---

## 🧠 One line each

| Service | Analogy | Stops | Remember |
|---|---|---|---|
| **AWS WAF** | Gate officer with a rulebook | SQLi, XSS, bots, HTTP and login floods (layer 7) | Count → logs → Block; CloudFront scope = us-east-1 |
| **Shield Standard** | Traffic police | Common SYN/UDP floods (layers 3, 4) | Free, automatic |
| **Shield Advanced** | Private emergency squad | Bigger DDoS + human help | $3,000/month, **1-year commitment** |
| **Origin lock** | Closed service gate | Attackers who skip CloudFront | VPC origins, or prefix list + secret header |

## 🔢 Numbers that show up in exams and incidents

| Item | Value |
|---|---|
| WCU per web ACL | max **5,000**; **1,500** in the basic price (2,500 from 1 Feb 2027) |
| WCU: core / known bad inputs / SQLi / IP reputation | 700 / 200 / 200 / 25 |
| WCU: Anti-DDoS / Bot Control | 50 / 50 |
| Rate-based rule | windows 1, 2, 5, 10 min; minimum limit **10**; max 10 rules per web ACL |
| IP set | 10,000 CIDRs |
| Requests per second per web ACL | 100,000 (can be raised) |
| Web ACLs per Region | 100 (can be raised) |
| Body inspection | ALB 8 KB default, 64 KB max; CloudFront/API Gateway 16 KB default, 64 KB max |
| Core rule set body limit | blocks bodies over **8 KB** |
| Log destination name | starts with `aws-waf-logs-` |
| CloudFront prefix list weight | **55** security group rules (default limit 60) |
| Shield Advanced protections | 1,000 per resource type |

## 💰 Prices (December 2026)

| Item | Until 31 Jan 2027 | From 1 Feb 2027 |
|---|---|---|
| Web ACL | $5.00/month | free |
| Rule or rule group | $1.00/month | free |
| Protected resource | free | **$0.01/hour (~$7.30/month)** |
| Requests | $0.60 per million | $0.60 per million |
| More than 1,500 WCU | +$0.20 per million per 500 WCU | included up to 2,500 |
| Anti-DDoS group | $20/month + $0.15 per million | included |
| Bot Control common | $10/month + $1 per million after 10 M | included |
| Bot Control targeted | $10/month + $10 per million after 1 M | $5 per million (premium) |
| CAPTCHA / Challenge | $0.40 per 1,000 / $0.40 per million | included |

| Shield | Price |
|---|---|
| Standard | **Free** |
| Advanced | **$3,000/month per organization, 1 year** + per GB out: CloudFront $0.025, ALB/Elastic IP $0.05 (first 100 TB) |
| WAF with Advanced | Web ACLs, rules, basic requests (to 50 billion/month) and the Anti-DDoS group included on protected resources |

## 🛠️ CLI you will actually type

```bash
# WAF (use --scope CLOUDFRONT --region us-east-1 for CloudFront)
aws wafv2 list-web-acls --scope REGIONAL --region ap-south-1
aws wafv2 get-web-acl-for-resource --resource-arn <ALB_ARN>
aws wafv2 associate-web-acl --web-acl-arn <WEB_ACL_ARN> --resource-arn <ALB_ARN>
aws wafv2 check-capacity --scope REGIONAL --rules file://rules.json --cli-binary-format raw-in-base64-out
aws wafv2 describe-managed-rule-group --scope REGIONAL --vendor-name AWS --name AWSManagedRulesCommonRuleSet

# Shield (API in us-east-1). 🛑 Never run create-subscription in a lab
aws shield get-subscription-state --region us-east-1
aws shield describe-attack-statistics --region us-east-1

# Origin lock
aws ec2 describe-managed-prefix-lists --filters Name=prefix-list-name,Values=com.amazonaws.global.cloudfront.origin-facing
```

## ✅ Best practices (ShopFast baseline)

1. **CloudFront in front, one web ACL there**, origin locked. Inspect once, pay once.
2. **Count first**, 1–2 weeks. Then Block, one group at a time.
3. Fix false positives with **override + label + path**, never by deleting the group.
4. Rule order: block list → Anti-DDoS → IP reputation → rate limits → managed groups → bots.
5. Strict rate limit on **login**; site-wide limit above your busiest real IP.
6. Redact `authorization` and `cookie` in the logs; alarm on jumps in `BlockedRequests`.
7. Auto Scaling **maximum** + budget alert, so an attack can't become a bill.
8. A practised **DDoS runbook** before every big sale.
9. Before **1 Feb 2027**: count web ACL associations and remove unused ones.

## 🎯 Exam cues

| If the question says… | Think… |
|---|---|
| "SQL injection / cross-site scripting" | **WAF** managed rules |
| "Too many requests from one IP" | WAF **rate-based rule** |
| "Block a country" | WAF **geo match** (or CloudFront geo restriction) |
| "DDoS protection, no additional cost" | **Shield Standard** |
| "24×7 DDoS response team, cost protection" | **Shield Advanced** |
| "Users bypass CloudFront and hit the ALB" | **VPC origins**, or prefix list + custom header |
| "Same WAF rules in all accounts" | **Firewall Manager** |
| "Protect an NLB from SQL injection" | WAF can't attach to NLB: use ALB or CloudFront |
| "Inspect all VPC traffic, filter domains" | **Network Firewall** |
