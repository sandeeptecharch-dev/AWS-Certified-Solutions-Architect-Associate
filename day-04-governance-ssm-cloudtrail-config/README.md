# 11.2 Governance & Operations: Systems Manager, CloudTrail & AWS Config (run, record and check ShopFast)

| | |
|---|---|
| **Level** | Beginner → Intermediate → Advanced (each concept file labels its parts 🟢 🟡 🔴) |
| **Prerequisites** | IAM roles and policies; EC2 basics; [2.7 security groups](../../02-vpc-networking/07-sg-nacl-flow-logs/README.md); [11.1 KMS](../01-data-security-acm-kms-secrets/02-kms/notes.md) helps; AWS CLI v2 signed in via `aws configure sso`; Python 3 |
| **Estimated cost** | Reading: free. 💰 **Systems Manager** on EC2: Session Manager, Run Command, Patch Manager, Inventory, standard parameters **free**; Automation $0.002/step. **CloudTrail**: event history free; first trail copy of management events free; data events $0.10/100k. **Config**: $0.003 per configuration item + $0.001 per rule evaluation. **All 3 labs in one 2-hour sitting: about $0.10** (one t3.micro + public IP, a few dozen config items, S3 cents) |
| **Time** | 3 hours for the three concepts and the labs |

**🎓 Learning outcomes.** After this topic you can:

1. Make EC2 a **managed node** (Agent, Role, Network), replace SSH and bastions with **Session Manager**, and run commands on hundreds of servers safely.
2. Patch a fleet on a schedule with **Patch Manager** and store settings in **Parameter Store**.
3. Read a **CloudTrail** event, build a secure **multi-Region / organization trail**, and answer "who did it?" in minutes.
4. Prove logs were not changed with **log file integrity validation**, and alert in seconds with **EventBridge**.
5. Turn on **AWS Config** cheaply, use managed rules, read a resource's **timeline**, and **auto-remediate** with SSM Automation.
6. Explain the difference between the three, and answer SAA-C03 / DOP-C02 scenario questions on governance and operations.

> ⚠️ **What was tested.** Every script and Terraform file here was checked **offline only**: `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0), `shellcheck`, and the Python helpers on sample data. **Nothing was run against a live AWS account.** Read each script before you run it.

---

## 🎯 Why this topic matters

> **Saturday, 2:13 AM IST.** A contractor's IAM user logs in **without MFA** from an unknown IP and opens **port 22 to the whole internet** on ShopFast's payments security group. Then it tries to **stop CloudTrail and AWS Config**.
> **What happened next, with all three services in place:**
> - **AWS Config** marks the security group **NON_COMPLIANT** in about 3 minutes and an **SSM Automation** runbook removes the rule. Total exposure: 3 minutes, not 6 weeks.
> - **CloudTrail** shows exactly **who, when, from which IP**, and that the attempts to stop logging were **blocked** by an SCP.
> - **Systems Manager Session Manager** means nobody at ShopFast ever needed port 22 in the first place.

| Question during an incident | Service | Answer it gives |
|---|---|---|
| "**Who** did it, when, from where?" | **CloudTrail** | `user/vendor-payments-dev`, 20:43:52 UTC, 103.21.58.77, console |
| "**What** does the resource look like, what did it look like, is it **allowed**?" | **AWS Config** | Port 22 open to 0.0.0.0/0 → NON_COMPLIANT → fixed at 20:46:52 |
| "**Fix it** on the servers / resources, safely, at scale" | **Systems Manager** | Automation closed the port; Session Manager replaces SSH; Patch Manager patches 380 servers |

## 🧠 The big analogy: the society's control room

Our VPC is a **gated housing society** (lesson 2.2). In 11.1 we met the society office's three security desks. Now meet the **control room** next to it:

| Who | AWS | One-line meaning |
|---|---|---|
| 🛠️ **The estate manager's office** with an **intercom to every flat** and a maintenance crew. Nobody hands out master keys | **Systems Manager** | Operates every server through the SSM Agent: shell, commands, patches, settings, runbooks. No SSH |
| 📒 **The gate register + CCTV**: name, flat, time, vehicle number for every movement, copies locked in the head office | **CloudTrail** | Records every API call: who, what, when, from where, and the result |
| 📸 **The building inspector** with a **photo album** of every flat and the society rulebook | **AWS Config** | Records each resource's configuration over time, checks it against rules, and calls the crew to fix violations |

## 🗺️ Where the three services sit in ShopFast

```mermaid
flowchart TB
  ENG["Engineers (SSO)"] -->|"start-session / send-command"| SSM["Systems Manager"]
  subgraph ACCT["shopfast-prod account · ap-south-1"]
    subgraph VPC["VPC 10.0.0.0/16"]
      EC2["orders-api EC2 fleet<br/>SSM Agent · no inbound rules"]
      SG["sg-payments"]
    end
    SSM -->|"Session / Run Command / Patch"| EC2
    PS["Parameter Store<br/>/shopfast/prod/orders-api/*"] --> EC2
    REC["AWS Config recorder + rules"] -->|"watches"| SG
    REC -->|"NON_COMPLIANT → remediation"| AUTO["SSM Automation runbook"]
    AUTO -->|"revoke port 22"| SG
  end
  ENG & EC2 & AUTO & REC -.->|"every API call"| CT["CloudTrail<br/>organization trail"]
  CT --> S3[("Log archive S3<br/>KMS · validated · Object Lock")]
  CT --> EB["EventBridge → SNS on-call"]
  REC --> S3
```

## ⚖️ The one comparison table to remember

| | Systems Manager | CloudTrail | AWS Config |
|---|---|---|---|
| Answers | "**Do** something on my servers/resources" | "**Who** did what, when, from where?" | "**What** is the configuration, what was it, is it **compliant**?" |
| Unit of data | Commands, sessions, parameters, patch states | **Events** (API calls) | **Configuration items** (resource snapshots) |
| On by default? | Agent on AWS AMIs; needs a role + network | **Event history: yes (90 days)** | **No**: turn on the recorder |
| Typical output | Shell, command output, compliance per node | JSON log files in S3, CloudWatch Logs, EventBridge | Timeline, compliance per rule, S3 history |
| Acts on its own? | Yes (Automation, State Manager, maintenance windows) | No (it records; EventBridge reacts) | Yes, via **remediation** (SSM Automation) |
| Price headline | Free on EC2 for the core tools; Automation $0.002/step | First management copy free; data events $0.10/100k | $0.003 per CI; $0.001 per evaluation |
| Exam cue | "No SSH / bastion", "patch fleet", "store config" | "Audit API calls", "who deleted", "prove logs unchanged" | "Compliance over time", "detect drift", "auto-remediate" |

## 📚 Reading path (one concept per folder)

| Step | Concept | What you learn | Code |
|---|---|---|---|
| 1 | [01-systems-manager](01-systems-manager/notes.md) | Managed nodes (A-R-N), Session Manager + port forwarding, Run Command rate control, Patch Manager + maintenance windows, Parameter Store, State Manager, Automation, DHMC, 2026 pricing changes | Terraform (instance role, session preferences, parameters, patch baseline + window, associations, lab instance) + CLI lab + `fleet_check.py` |
| 2 | [02-cloudtrail](02-cloudtrail/notes.md) | Management vs data vs network activity events, event history, multi-Region and organization trails, SSE-KMS, log file validation, CloudWatch Logs + EventBridge, Insights, CloudTrail Lake, protecting the trail | Terraform (KMS, bucket, trail, 6 alarms, EventBridge) + CLI lab + `who_did_it.py` |
| 3 | [03-aws-config](03-aws-config/notes.md) | Recorder, configuration items, managed/custom rules, remediation, timeline, advanced queries, conformance packs, aggregators, cost control | Terraform (recorder, 10 rules, auto-remediation, alerts) + CLI lab + `config_report.py` |
| 4 | [labs.md](labs.md) → [solutions.md](solutions.md) | Easy (no-SSH server), Medium (who opened port 22?), Real-world (Config catches and fixes it) | |
| 5 | [cheatsheet.md](cheatsheet.md) | One-page revision | |

## 📁 Folder map

```
02-governance-ssm-cloudtrail-config/
├── README.md                # this file: story, analogy, where each service sits, comparison
├── 01-systems-manager/      # notes.md + code/terraform + code/cli (lab, cleanup, fleet_check.py)
├── 02-cloudtrail/           # notes.md + code/terraform + code/cli (lab, cleanup, who_did_it.py)
├── 03-aws-config/           # notes.md + code/terraform + code/cli (lab, cleanup, config_report.py)
├── labs.md  solutions.md  cheatsheet.md
└── linkedin-post.md  linkedin-image.svg  linkedin-image.png   # in the lesson zip only
```

---

**Next topic:** **11.3 WAF & Shield**. Today we detect and fix bad changes *inside* ShopFast. Next we stop bad traffic *before* it reaches CloudFront and the ALB: SQL injection, bots and DDoS. CloudTrail will log every WAF rule change, and Config's `wafv2-webacl-not-empty` rule checks that the web ACL is really there.
