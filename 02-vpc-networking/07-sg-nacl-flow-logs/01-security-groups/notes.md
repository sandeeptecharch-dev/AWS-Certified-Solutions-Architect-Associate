# 2.7.1 Security Groups: the door guard at every ShopFast server

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [2.2 VPC foundations](../../02-vpc-foundations/notes.md), [2.3 Subnets](../../03-subnets/notes.md) |
| **Estimated cost** | Security groups are **free**. Lab: 2 × `t3.micro` (free tier, else ~$0.0112/hour each in Mumbai) + public IPv4 ($0.005/hour per address) |
| **Learning outcomes** | Explain stateful filtering, build an ALB → app → DB chain with **SG referencing**, lock the default SG, audit for `0.0.0.0/0` on risky ports, and know the limits that bite at scale |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, `py_compile`). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> ShopFast's orders database (Aurora PostgreSQL) had one extra rule: `5432 from 10.0.0.0/16`, added "for a quick debug".
> A marketing CMS container in the same VPC was hacked through an old plugin. It scanned the VPC, found port 5432 open, and tried stolen passwords.
> The fix was one line: allow 5432 **only from the security group of the orders API** (`sg-app`), not from an IP range.

---

## 2. 🧠 Simple analogy

Every flat in the society has its own **door guard** with a guest list.

| Door guard | Security group |
|---|---|
| Stands at **one flat's door**, not at the building gate | Attached to an **ENI** (elastic network interface: the network card of an EC2 instance, ECS task, ALB, RDS, Lambda in a VPC) |
| Has a **guest list** only. No "banned" list | **Allow rules only**. Anything not listed is denied |
| Remembers who **left** the flat, lets them back in without checking | **Stateful**: replies to allowed traffic are allowed automatically |
| Guest list can say "anyone wearing a **Swiggy uniform**" instead of names | **SG referencing**: "anyone in `sg-app`", not a list of IPs |
| One flat can have up to 5 guards, each with their own list | Up to **5 SGs per ENI** (raise to 16). Lists are **merged** |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Security group (SG):** a virtual firewall for an **ENI**. It filters traffic **in** (inbound rules) and **out** (outbound rules).
- **A rule** = protocol + port range + source (inbound) or destination (outbound) + optional description. Example: `TCP 5432 from sg-app "orders API to Aurora"`.
- **Allow only.** No deny rules. If no rule matches, the packet is dropped silently (the caller sees a **timeout**, not "connection refused").
- **Stateful.** If a request is allowed in, the reply goes out. If a request is allowed out, the reply comes in. You never open "return ports".
- **New custom SG:** no inbound rules (nothing can come in) and one outbound rule (all traffic to `0.0.0.0/0`).
- **Default SG:** every VPC has one. It allows inbound from **members of the same SG** and all outbound. Anything launched without an SG gets it. You can't delete it.
- Changes apply **immediately**. No reboot.

### 🟡 Intermediate

- **SG referencing (the most important trick).** A source can be another SG: `5432 from sg-app`. Any ENI in `sg-app` is allowed, whatever its IP. ECS tasks and Auto Scaling instances get new IPs all day; the rule never needs updating.
- **Self-reference:** `all traffic from sg-cache itself` lets members of one cluster (ElastiCache, Kafka brokers) talk to each other.
- **Merging:** with several SGs on one ENI, AWS takes the **union** of all their rules. There is no rule order and no conflict.
- **Outbound rules matter.** The default "all outbound" is convenient but lets malware call home. ShopFast's data tier has **no outbound rules at all** (replies still work because SGs are stateful).
- **Prefix lists:** a named set of CIDRs. AWS-managed examples: `com.amazonaws.ap-south-1.s3` (for gateway endpoints) and `com.amazonaws.global.cloudfront.origin-facing` (only CloudFront may reach the ALB). Customer-managed lists hold office IPs in one place.
- **Where SGs apply:** EC2, ECS tasks (`awsvpc` mode), EKS pods (security groups for pods), ALB and NLB, RDS/Aurora, ElastiCache, Lambda in a VPC, interface VPC endpoints, EFS mount targets. **Not** on gateway endpoints, NAT gateways or the Internet Gateway.
- **Across VPCs:** you can reference an SG in a **peered VPC (same Region)** and, after you enable it, across a **Transit Gateway** in the same Region (lesson 2.9).

### 🔴 Advanced

- **Connection tracking.** "Stateful" works because each ENI keeps a table of open flows. Established TCP flows stay tracked for **5 days of idle time** by default; you can lower it (60 s to 5 days) per ENI.
  - When you **remove a rule**, already-tracked connections keep working until they close or time out. New ones are blocked.
  - A flow is **not tracked** if an inbound rule allows all traffic from `0.0.0.0/0` and an outbound rule allows all traffic back. That is faster, but rule removal then cuts the flow at once.
  - At very high connection rates the table can fill up. Watch the ENA metric `conntrack_allowance_exceeded` on busy instances.
- **Limits (default):** 2,500 SGs per Region, **60 inbound + 60 outbound** rules per SG (IPv4 and IPv6 counted separately), 5 SGs per ENI (adjustable to 16). Rules per SG × SGs per ENI can't exceed **1,000**. A prefix list counts as its **max entries** toward the rule quota.
- **Sharing (since Oct 2024):** *security group VPC associations* let one SG be used in several VPCs of the same Region, and *shared security groups* let you share an SG with other accounts in your AWS Organization (for shared VPCs).
- **Governance at scale:** AWS Firewall Manager pushes baseline SGs to every account; AWS Config rules (`restricted-ssh`, `vpc-default-security-group-closed`) and Security Hub controls (EC2.2, EC2.19) flag risky rules. The console's **Related resources** tab (2026) shows every ENI, instance and endpoint using an SG before you change it.
- **Not a WAF.** SGs see IPs and ports, not URLs or SQL. Use AWS WAF on the ALB/CloudFront for layer 7 attacks (module 11).

---

## 4. 🗺️ Architecture diagram

### 4a. The ShopFast SG chain

```mermaid
flowchart LR
  NET["Internet<br/>(via CloudFront)"] -->|"443 from CloudFront<br/>prefix list"| ALB["sg-alb<br/>ALB"]
  ALB -->|"8080 from sg-alb"| APP["sg-app<br/>ECS orders-api"]
  APP -->|"5432 from sg-app"| DB[("sg-db<br/>Aurora")]
  APP -->|"6379 from sg-app"| RC[("sg-cache<br/>ElastiCache")]
  APP -->|"443 from sg-app"| EP["sg-endpoints<br/>interface endpoints"]
  MKT["marketing CMS<br/>sg-cms"] -. "❌ 5432 not in sg-db's list" .-> DB
```

### 4b. Stateful in one picture

```
 orders-api 10.0.16.25:49152  ──SYN──►  Aurora 10.0.64.10:5432
   sg-app outbound: 5432 → sg-db ✅         sg-db inbound: 5432 from sg-app ✅
 orders-api 10.0.16.25:49152  ◄──SYN-ACK──  Aurora 10.0.64.10:5432
   reply allowed automatically (tracked)    sg-db has NO outbound rules, still fine
```

---

## 5. ⚖️ When to use / when NOT to use

| Use security groups when… | Use something else when… |
|---|---|
| You control access **per workload** (app → DB) | You need an explicit **deny** for an IP range → **NACL** (2.7.2) |
| Sources change IPs all the time (ECS, Auto Scaling) → reference the SG | You must block a whole subnet from the internet no matter what SGs say → **NACL** or **VPC Block Public Access** |
| Least privilege between tiers | Inspect URLs, headers, SQL injection → **AWS WAF** |
| Simple, free, no throughput impact | Deep packet inspection, domain-based egress filtering, IDS/IPS → **AWS Network Firewall** |
| | Org-wide baseline rules in 100 accounts → **Firewall Manager** on top of SGs |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **VPC → Security groups → Create.** Name `shopfast-app-sg`, VPC `shopfast-prod`.
2. Inbound: **Custom TCP 8080**, source = `shopfast-alb-sg` (start typing `sg-`). Description "ALB to orders-api".
3. Outbound: delete "All traffic". Add **PostgreSQL 5432 → shopfast-db-sg** and **HTTPS 443 → 0.0.0.0/0** (or the endpoints SG).
4. Open `shopfast-db-sg` → inbound **5432 from shopfast-app-sg**. Leave outbound **empty**.
5. Check the **Related resources** tab before you edit an SG in production.

### 6b. AWS CLI 🟡

```bash
# Create the database SG in the prod VPC
aws ec2 create-security-group --vpc-id vpc-0prod1111aaaa --group-name shopfast-db-sg \
  --description "Aurora orders DB: 5432 from orders API only" \
  --tag-specifications 'ResourceType=security-group,Tags=[{Key=Name,Value=shopfast-db-sg},{Key=Project,Value=shopfast}]' \
  --query GroupId --output text
# Expected: sg-0db1234567890abcd

# Allow 5432 only from members of sg-app (SG referencing, no IPs)
aws ec2 authorize-security-group-ingress --group-id sg-0db1234567890abcd --ip-permissions \
  'IpProtocol=tcp,FromPort=5432,ToPort=5432,UserIdGroupPairs=[{GroupId=sg-0app1234567890abcd,Description="orders-api to Aurora"}]' \
  --query 'SecurityGroupRules[0].SecurityGroupRuleId' --output text
# Expected: sgr-0a1b2c3d4e5f60718

# Remove the default "all outbound" rule (DB only answers, it never starts connections)
aws ec2 revoke-security-group-egress --group-id sg-0db1234567890abcd \
  --ip-permissions 'IpProtocol=-1,IpRanges=[{CidrIp=0.0.0.0/0}]' --query Return
# Expected: true

# Find every SG in the Region that opens SSH (22) to the whole internet
aws ec2 describe-security-groups --filters Name=ip-permission.from-port,Values=22 \
  Name=ip-permission.cidr,Values=0.0.0.0/0 --query 'SecurityGroups[].[GroupId,GroupName,VpcId]' --output table
# Expected: an empty table (anything listed is a finding)

# Which ENIs use this SG? (check before you change or delete it)
aws ec2 describe-network-interfaces --filters Name=group-id,Values=sg-0db1234567890abcd \
  --query 'NetworkInterfaces[].[NetworkInterfaceId,InterfaceType,Description]' --output table
# Expected: the Aurora instances' ENIs (Description "RDSNetworkInterface")
```

Full lab scripts: [code/cli/create-sg-lab.sh](code/cli/create-sg-lab.sh), [code/cli/test-from-web.sh](code/cli/test-from-web.sh), [code/cli/cleanup.sh](code/cli/cleanup.sh). Read-only audit: [code/cli/sg_audit.py](code/cli/sg_audit.py).

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) builds the full ShopFast chain (ALB, app, DB, cache, endpoints) with one resource per rule, empties the default SG, and keeps the DB SG egress-free.

```hcl
# One resource per rule (AWS provider 5+ style). Easier diffs, each rule gets its own ID and tags.
resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  security_group_id            = aws_security_group.this["db"].id
  referenced_security_group_id = aws_security_group.this["app"].id   # SG referencing, no CIDR
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  description                  = "orders-api to Aurora PostgreSQL"
}

# Lock the VPC's default SG: no rules at all, so nothing launched "by accident" can talk.
resource "aws_default_security_group" "locked" {
  vpc_id = aws_vpc.this.id
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- **Reference SGs, not CIDRs**, inside the VPC. CIDRs only at the edge (CloudFront prefix list, office VPN range).
- **No SSH at all.** Use SSM Session Manager (port 443 outbound only). Port 22 open to `0.0.0.0/0` is an automatic Security Hub finding.
- Lock the **default SG** (no rules). Write a **description on every rule** (who asked, why, ticket number).
- Restrict **outbound** on data tiers. A DB that can't start connections can't leak data to the internet.

### 📈 Scalability & HA
- SGs are not a box: no throughput limit, no single point of failure, same in every AZ.
- Plan for **quotas**: 60 rules per SG; prefix lists count as their max size. Split by purpose (`sg-app-core`, `sg-app-partners`) rather than one giant SG.
- Busy NLB-fronted services: watch `conntrack_allowance_exceeded` and consider untracked rules or larger instances.

### 👀 Monitoring & alerts
- **CloudTrail → EventBridge** rule on `AuthorizeSecurityGroupIngress` with `0.0.0.0/0` → SNS to the security team within a minute.
- **AWS Config** `restricted-ssh`, `restricted-common-ports`, `vpc-default-security-group-closed`; **Security Hub** for the dashboard.
- **Flow Logs** (2.7.3): a `REJECT` on 5432 from an unknown source is your early warning.

### 💰 Cost
- SGs are **free**. The cost of a bad SG is the incident. The checks around it are cheap: AWS Config ~ $0.003 per configuration item recorded + ~$0.001 per rule evaluation (us-east-1 list price; check Mumbai), EventBridge rules on CloudTrail management events are free to match.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| `5432 from 10.0.0.0/16` "just for now" | Any compromised workload in the VPC can reach the DB | `5432 from sg-app` only |
| SSH 22 or RDP 3389 from `0.0.0.0/0` | Bots brute-force within minutes | Session Manager, no inbound admin ports |
| Expecting a **deny** rule in an SG | There is none; you can't block one IP with an SG | NACL deny rule or WAF IP set |
| Opening return ports on an SG "to be safe" | Wider attack surface, no benefit (SGs are stateful) | Remove them |
| Referencing an SG across Regions | Rule can't be created | Use CIDRs or prefix lists for inter-Region |
| Removing a rule and expecting live sessions to drop | Tracked connections keep working | Also restart the app, or rely on idle timeout |
| Deleting an SG still used by an ENI | `DependencyViolation` error | Check **Related resources** / `describe-network-interfaces` first |
| Leaving launch wizard SGs (`launch-wizard-7`) around | Forgotten 22/0.0.0.0/0 rules | Audit with `sg_audit.py`, delete unused SGs |

---

## 9. 🧪 Practice lab

[Lab 1 (Easy)](../labs.md#-lab-1-easy-build-the-security-group-chain) builds a web server and a fake database, connects them with SG referencing, and proves stateful replies with SSM Run Command. Answers in [solutions.md](../solutions.md).

Quick paper exercise: the ALB SG allows 443 from `0.0.0.0/0`. The app SG allows 8080 from `sg-alb`. A developer's laptop on the office VPN (`172.21.0.0/22`) calls the app task's private IP on 8080. Does it work? *(Answer: no. The laptop is not a member of `sg-alb`. Add a rule from the VPN CIDR only if really needed.)*

---

## 10. 🎤 Interview & certification questions

1. **Web servers in an Auto Scaling group must reach RDS. IPs change all the time. How do you write the rule?** RDS SG inbound 3306/5432 **from the web tier's SG**. No IPs to maintain.
2. **You need to block one malicious IP from reaching your ALB. Can an SG do it?** No, SGs only allow. Use a **NACL deny** on the public subnets, or (better for HTTP) an **AWS WAF IP set** on the ALB.
3. **The DB SG has no outbound rules. Will query results reach the app?** Yes. SGs are **stateful**: replies to allowed inbound connections are always allowed.
4. **You removed a rule, but an existing session still works. Why?** Connection tracking: existing tracked flows survive rule changes until they close or idle out.
5. **Security Hub flags "EC2.2 default security group should not allow traffic". What do you do?** Remove all inbound and outbound rules from every VPC's default SG, and make sure nothing uses it.

---

## 11. 📝 Cheat sheet

- ENI level · **stateful** · **allow only** · all rules evaluated (union) · changes apply instantly.
- New SG: 0 inbound, all outbound. Default SG: same-SG inbound + all outbound (lock it).
- Reference SGs inside the VPC; prefix lists for CloudFront/S3/office ranges.
- Limits: 60 in + 60 out per SG · 5 (→16) SGs per ENI · 1,000 rules per ENI · 2,500 SGs per Region.
- Timeout (not "refused") = usually SG or NACL.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [2.7.2 Network ACLs](../02-network-acls/notes.md): the checkpost at the building entrance that remembers nobody.
