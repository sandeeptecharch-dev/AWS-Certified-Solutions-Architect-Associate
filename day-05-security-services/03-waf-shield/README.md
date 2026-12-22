# 11.3 AWS WAF & AWS Shield: protect ShopFast's front door

| | |
|---|---|
| **Level** | Beginner → Intermediate → Advanced (each concept file labels its parts 🟢 🟡 🔴) |
| **Prerequisites** | HTTP basics; [2.7 security groups](../../02-vpc-networking/07-sg-nacl-flow-logs/README.md); what CloudFront and an ALB do; AWS CLI v2 signed in via `aws configure sso`; Python 3 |
| **Estimated cost** | Reading: free. **Shield Standard: free.** 💰 **WAF** until 31 Jan 2027: $5/month per web ACL + $1 per rule + $0.60 per million requests; from **1 Feb 2027**: ~$7.30/month per protected resource + $0.60 per million. 💰 **Labs: about $0.05 per hour, $0.10 for a 2-hour sitting** (~$35 if you forget them for a month). 🛑 **Shield Advanced: $3,000/month with a 1-year commitment. Never subscribe for a lab** |
| **Time** | 2.5 hours for both concepts and the labs |

**🎓 Learning outcomes.** After this topic you can:

1. Explain why a security group can't stop a SQL injection or an HTTP flood, and what can.
2. Build a **web ACL** with managed rules and rate limits for CloudFront or an ALB.
3. Roll out rules safely: **Count → read logs → fix false positives → Block**.
4. Tell layer 3, 4 and 7 attacks apart, and say which AWS service stops each.
5. **Close the origin back door** so nobody can walk around CloudFront.
6. Decide with real numbers whether **Shield Advanced** is worth it.

> ⚠️ **What was tested.** Everything here was checked **offline only**: `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0), `shellcheck`, the Python helpers on sample data, and a dry run of the lab scripts against a local AWS mock. **Nothing was run against a live AWS account.** The mock can't imitate WAF's decisions, so check the expected 403 and 429 results yourself. Read each script before you run it.

---

## 🎯 Why this topic matters

> **Diwali sale, Sunday 8 November 2026.** Four minutes after opening, bots try 40,000 stolen passwords and flood the search page. Checkout is down for **23 minutes**.
> The team adds WAF at CloudFront. The site returns. One hour later it falls again: the attackers found the **load balancer's own address** and skipped CloudFront completely.
> The fix needed **both** halves of this lesson: a guard who reads each request, **and** a closed back door.

## 🧠 The big analogy: the main gate

In 11.1 we met the society office. In 11.2, the control room. Today we stand at the **main gate**:

| Who | AWS | One-line meaning |
|---|---|---|
| 🚓 **Traffic police** on the public road | **Shield** | Stops a crowd of fake vehicles from jamming the road (network floods) |
| 👮 **The gate officer with a rulebook** | **WAF** | Reads each visitor's form and stops the bad ones (bad requests) |
| 🚪 **The closed service gate** | **Origin lock** | Nobody enters from the back |

## 🗺️ Which attack is stopped where?

```mermaid
flowchart LR
  T["Internet traffic"] --> S["Shield Standard<br/>SYN / UDP floods<br/>(layers 3, 4)"]
  S --> W["WAF web ACL<br/>SQLi · XSS · bots ·<br/>login and HTTP floods<br/>(layer 7)"]
  W --> C["CloudFront"]
  C --> O["Origin lock<br/>only CloudFront passes"]
  O --> A["ALB → ECS → Aurora"]
```

## ⚖️ The one comparison table to remember

| | Security group | AWS WAF | Shield Standard | Shield Advanced |
|---|---|---|---|---|
| Looks at | IP, port | HTTP request content | Network packets | Packets + requests |
| Layer | 3, 4 | 7 | 3, 4 | 3, 4, 7 |
| Stops | Wrong port or source | SQLi, XSS, bots, floods per IP | Common SYN/UDP floods | Bigger and smarter DDoS, with human help |
| Attached to | Network interface | CloudFront, ALB, API Gateway… | Everything, automatic | Resources you choose |
| Price | Free | Per resource/rule + requests | Free | $3,000/month, 1 year |
| Exam cue | "allow port 443 from…" | "SQL injection", "rate limit" | "no extra cost" | "SRT", "cost protection" |

## 📚 Reading path (one concept per folder)

| Step | Concept | What you learn | Code |
|---|---|---|---|
| 1 | [01-aws-waf](01-aws-waf/notes.md) | Web ACLs, managed rules, rate limits, Count mode, labels, WCU, logs, the February 2027 price change | Terraform web ACL + lab scripts + `waf_log_report.py` + `waf_cost.py` |
| 2 | [02-aws-shield](02-aws-shield/notes.md) | DDoS layers, Standard vs Advanced, Anti-DDoS rule group, origin lock, DDoS runbook | Terraform origin lock + optional Shield Advanced + `edge_audit.py` + `shield_decision.py` |
| 3 | [labs.md](labs.md) → [solutions.md](solutions.md) | Easy (Count, then Block), Medium (false positive + login flood), Real-world (DDoS game day) | |
| 4 | [cheatsheet.md](cheatsheet.md) | One-page revision | |

## 📁 Folder map

```
03-waf-shield/
├── README.md               # this file: story, analogy, comparison, reading path
├── 01-aws-waf/             # notes.md + code/terraform + code/cli (lab, attack-sim, log report, cost)
├── 02-aws-shield/          # notes.md + code/terraform + code/cli (origin lock, audit, decision)
├── labs.md  solutions.md  cheatsheet.md
└── linkedin-post.md  linkedin-image.svg  linkedin-image.png   # in the lesson zip only
```

---

**Next topic:** [11.4 Network Firewall & Firewall Manager](../04-network-firewall-firewall-manager/README.md). Today we guarded ShopFast's *web* door. Next we filter **all** traffic in the VPC, and push one security baseline to every ShopFast account.
