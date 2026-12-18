# 2.7 Security Groups, NACLs & VPC Flow Logs: who may talk to the orders database?

| | |
|---|---|
| **Level** | Beginner → Intermediate → Advanced (each concept file labels its parts) |
| **Prerequisites** | [2.3 Subnets](../03-subnets/notes.md), [2.4 Route tables](../04-route-tables/notes.md), [2.5 Internet Gateway](../05-internet-gateway/notes.md); AWS CLI v2 signed in via `aws configure sso` |
| **Estimated cost** | Reading: free. Security groups and NACLs: **always free**. 💰 Flow Logs: you pay for the logs (Mumbai: $0.67/GB into CloudWatch Logs, $0.335/GB delivered to S3). Labs: 2 × `t3.micro` (free tier, else ~$0.03/hour together incl. public IPv4) + a few cents of logs. |
| **Time** | 2–3 hours for the three concepts and the labs |

**🎓 Learning outcomes.** After this topic you can:

1. Build a **security group chain** (ALB → app → database) using **SG referencing** instead of IP ranges.
2. Explain **stateful vs stateless** with a real packet, and open the right **ephemeral ports** on a NACL.
3. Use a **network ACL** for what it is good at: subnet guard rails and fast **deny** rules.
4. Turn on **VPC Flow Logs** with a custom format, send them to CloudWatch Logs or S3, and read `ACCEPT` / `REJECT` records.
5. Troubleshoot "connection timed out" in minutes: route? SG? NACL? app?
6. Estimate the monthly cost of flow logs in `ap-south-1` (Mumbai) and keep it low.

> ⚠️ The scripts and Terraform in this topic were written and checked **offline** (`terraform validate`, `shellcheck`, Python tests on sample data). They have **not been run against a live AWS account**. Read each script before you run it.

---

## 🎯 Why this topic matters

> **Big Billion Day, 11:40 PM.** A database admin "temporarily" opened the orders database to the whole VPC (`10.0.0.0/16`, port 5432).
> Three weeks later, a hacked marketing CMS container in the same VPC used that rule to scan and log in to Aurora.
> Nobody noticed for 6 days, because **Flow Logs were switched off** to "save money".
> One SG rule and one missing log turned a small bug into a data-breach report.

## 🧠 The big analogy: guards, gates and the visitor register

Our VPC is a **gated housing society** (lesson 2.2). Subnets are buildings, servers are flats.

| Real world | AWS | Remembers you? | One-line meaning |
|---|---|---|---|
| A **guard at each flat's door** with a guest list | **Security group** (SG) | ✅ Yes (stateful) | Allow-only list on each network card (ENI). If you went out, you may come back in |
| A **checkpost at each building's entrance** with a numbered rulebook | **Network ACL** (NACL) | ❌ No (stateless) | Allow **and deny** rules on the subnet, read top-down, checked both ways |
| The **visitor register / CCTV log** at the gates | **VPC Flow Logs** | — | Who went where, which port, how many bytes, **ACCEPT or REJECT**. Never what was in the bag |

## 🗺️ A packet's journey through ShopFast (the target design)

```mermaid
flowchart LR
  U["Customer<br/>49.36.x.x"] -->|"HTTPS 443"| IGW["Internet Gateway"]
  subgraph VPC["shopfast-prod VPC 10.0.0.0/16 (ap-south-1)"]
    subgraph PUB["Public subnet 10.0.0.0/24 · NACL nacl-public"]
      ALB["ALB<br/>sg-alb: 443 from 0.0.0.0/0"]
    end
    subgraph APP["App subnet 10.0.16.0/20 · NACL nacl-app"]
      ECS["ECS task orders-api<br/>sg-app: 8080 from sg-alb"]
    end
    subgraph DATA["Data subnet 10.0.64.0/24 · NACL nacl-data"]
      DB[("Aurora PostgreSQL<br/>sg-db: 5432 from sg-app")]
    end
  end
  IGW --> ALB -->|"8080"| ECS -->|"5432"| DB
  FL["VPC Flow Logs<br/>→ S3 (Parquet) + CloudWatch (REJECTs)"] -.- VPC
```

Every hop passes **two checks**: the NACL of the subnet (entering and leaving), then the SG of the ENI. Flow Logs record the verdict on every ENI.

## ⚖️ The one comparison table to remember

| | Security group | Network ACL |
|---|---|---|
| Works at | **ENI** (instance, task, ALB, RDS, endpoint) | **Subnet** (every ENI inside it) |
| State | **Stateful**: reply traffic is allowed automatically | **Stateless**: you must allow the reply (ephemeral ports) |
| Rules | **Allow only** | **Allow and deny** |
| Order | All rules are checked; any match allows | Lowest rule number first; **first match wins** |
| Sources | CIDR, IPv6, **another SG**, prefix list | CIDR only |
| Default (new custom one) | Inbound: nothing. Outbound: all | **Deny all** both ways |
| Default (VPC's own) | Allows traffic from members of the same SG | Allows all in and out |
| Typical ShopFast use | **Main control**: "only sg-app may reach sg-db:5432" | **Guard rails**: block a bad IP range, keep data subnets away from the internet |
| Limits (default) | 60 inbound + 60 outbound rules per SG, 5 SGs per ENI (up to 16) | 20 inbound + 20 outbound rules (up to 40) |
| Cost | Free | Free |

### 🧭 "Connection timed out" in 5 questions

```mermaid
flowchart TD
  T["Timeout from A to B"] --> R{"Route to B in A's<br/>route table? (2.4)"}
  R -->|No| FIXR["Fix the route"]
  R -->|Yes| F{"Flow Logs on B's ENI?"}
  F -->|"No record at all"| NR["Packet never arrived:<br/>route, NACL on A's side,<br/>or wrong IP / DNS"]
  F -->|"REJECT on ingress"| SG{"Does B's SG allow<br/>A's SG / IP on that port?"}
  SG -->|No| FIXSG["Add an SG rule<br/>(reference A's SG)"]
  SG -->|Yes| NACL["NACL on B's subnet<br/>denies inbound"]
  F -->|"ACCEPT in, REJECT out<br/>(or no reply)"| EPH["NACL blocks the reply:<br/>open ephemeral ports 1024-65535"]
  F -->|"ACCEPT both ways"| APPX["Network is fine:<br/>check the app, OS firewall, TLS"]
```

## 📚 Reading path (one concept per folder)

| Step | Concept | What you learn | Code |
|---|---|---|---|
| 1 | [01-security-groups](01-security-groups/notes.md) | Stateful, allow-only, SG referencing, default SG, outbound rules, prefix lists, connection tracking, shared SGs and multi-VPC associations | Terraform 3-tier SG chain + CLI lab (2 EC2s, test with SSM) + `sg_audit.py` |
| 2 | [02-network-acls](02-network-acls/notes.md) | Stateless, rule numbers, first match wins, ephemeral ports, deny rules, default vs custom NACL, NACL vs SG | Terraform public/app/data NACLs + CLI break-and-fix lab + `nacl_check.py` (offline simulator) |
| 3 | [03-vpc-flow-logs](03-vpc-flow-logs/notes.md) | VPC / subnet / ENI scope, destinations (CloudWatch, S3, Firehose), record fields v2–v12, custom format, what is **not** logged, Logs Insights and Athena queries, cost | Terraform (S3 Parquet + CloudWatch REJECT alarm) + CLI lab + `flow_log_explain.py`, `flow_cost.py` |
| 4 | [labs.md](labs.md) → [solutions.md](solutions.md) | 3 labs: Easy (SG chain), Medium (NACL break-and-fix), Real-world (find the attacker in Flow Logs) | |
| 5 | [cheatsheet.md](cheatsheet.md) | One-page revision | |

## 📁 Folder map

```
07-sg-nacl-flow-logs/
├── README.md               # this file: analogy, comparison, troubleshooting guide
├── 01-security-groups/     # notes.md + code/terraform (SG chain) + code/cli (lab, sg_audit.py)
├── 02-network-acls/        # notes.md + code/terraform (3 NACLs) + code/cli (lab, nacl_check.py)
├── 03-vpc-flow-logs/       # notes.md + code/terraform (S3 + CloudWatch) + code/cli (lab, queries, flow_log_explain.py, flow_cost.py)
├── labs.md  solutions.md  cheatsheet.md
└── linkedin-post.md  linkedin-image.svg  linkedin-image.png   # in the lesson zip
```

---

**Next topic:** [2.8 VPC endpoints & PrivateLink](../08-vpc-endpoints/notes.md) (already written). Now that you control *who* may talk inside ShopFast, the next question is *how* private payments containers reach S3, ECR and Secrets Manager without any internet path. Endpoints also use SGs (interface endpoints) and show up in Flow Logs (`traffic-path = 7`), so everything here carries straight over.
