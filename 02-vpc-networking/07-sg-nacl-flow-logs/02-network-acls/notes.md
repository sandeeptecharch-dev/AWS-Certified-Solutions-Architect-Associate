# 2.7.2 Network ACLs: the checkpost at every building entrance

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [2.7.1 Security groups](../01-security-groups/notes.md), [2.3 Subnets](../../03-subnets/notes.md) |
| **Estimated cost** | Network ACLs are **free**. Lab reuses the Lab 1 instances (free tier, else ~$0.03/hour for both incl. public IPv4) |
| **Learning outcomes** | Explain stateless filtering, read a NACL top-down (first match wins), open the right **ephemeral ports**, use **deny** rules, and decide when a NACL adds value over SGs |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, Python tests). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> At 11 PM a platform engineer "hardened" ShopFast's data subnets with a new NACL: inbound `5432 from the app subnets`, outbound `5432 to the app subnets`. Looks symmetric. Looks safe.
> Within a minute, every checkout timed out. Aurora was receiving queries, but its **replies** went to the app's ephemeral port (for example 49152), not 5432. The NACL dropped all of them.
> NACLs are **stateless**. They do not know a packet is a reply. You must allow the return ports yourself.

---

## 2. 🧠 Simple analogy

Every building in the society has a **checkpost** at its entrance with a printed, numbered rulebook.

| Building checkpost | Network ACL |
|---|---|
| Guards the **whole building**, not one flat | Attached to a **subnet**; applies to every ENI in it |
| Checks people going **in and out**, every time | Separate **inbound** and **outbound** rules |
| Has **no memory**. Your coming back is a new check | **Stateless**: the reply needs its own allow rule |
| Reads the rulebook **from rule 1 down** and stops at the first matching line | **Lowest rule number first, first match wins** |
| The rulebook can say **"never let this person in"** | **Deny** rules exist (SGs have none) |
| Last line, always: "everyone else: no entry" | The `*` rule: **deny all** (can't be removed) |
| People moving between flats in the **same building** don't pass the checkpost | Traffic **inside one subnet** is not checked by the NACL |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Network ACL (NACL, network access control list):** an optional firewall at the **subnet** boundary. Every subnet is associated with **exactly one** NACL. One NACL can serve many subnets.
- **Rules:** rule number (1–32766), protocol, port range, source/destination **CIDR**, and **ALLOW or DENY**.
- **Evaluation:** in rule-number order, lowest first. The **first match decides**. If nothing matches, the `*` rule **denies**.
- **Default NACL** (comes with every VPC): allows **all** inbound and outbound. That's why beginners never notice NACLs.
- **Custom NACL** (one you create): **denies everything** until you add rules.
- **Stateless:** inbound and outbound are checked **separately**, for every packet, with no memory.

### 🟡 Intermediate

- **Ephemeral ports.** A client picks a random high port as its source (for example `10.0.16.25:49152 → 10.0.64.10:5432`). The reply goes back **to that port**. Which range?
  - Linux: 32768–60999 · Windows: 49152–65535 · **ELB, NAT gateway, Lambda: 1024–65535**.
  - ShopFast rule: allow **1024–65535** for return traffic, limited to the right **CIDR**.
- **Number with gaps** (100, 110, 120 … or 100, 200 …) so you can insert a rule later (for example a deny at 50).
- **Deny rules go first.** A deny at 200 after an allow-all at 100 **never matches**.
- **CIDRs only.** NACLs can't reference SGs or prefix lists.
- **What a NACL never filters:** traffic to the Amazon DNS server (VPC base + 2), the instance metadata service (169.254.169.254), Amazon Time Sync, DHCP and the VPC router's reserved addresses.
- **Order of checks:** inbound packet → subnet **NACL inbound** → ENI **SG inbound**. Outbound reply → **SG** (stateful, allowed) → **NACL outbound** (must allow).

### 🔴 Advanced

- **Limits:** 200 NACLs per VPC; **20 inbound + 20 outbound** rules per NACL (adjustable to 40, AWS warns of possible performance impact). IPv4 and IPv6 rules share the quota.
- **IPv6:** a dual-stack subnet needs **separate `::/0` rules**. A NACL with only IPv4 rules silently drops IPv6.
- **Why NACLs are "guard rails", not the main control:** they can't follow moving IPs (no SG referencing), they double the rule work (both directions), and a mistake hits **every** ENI in the subnet. ShopFast uses them for:
  1. **Fast blocking** of a bad CIDR during an attack (seconds, no app deploy).
  2. **Tier isolation**: data subnets accept only the app subnets' CIDRs, even if someone later opens an SG too wide.
  3. **Compliance**: PCI (Payment Card Industry) auditors like a second, independent layer.
- **Newer, stronger guard rail: VPC Block Public Access** (Nov 2024). One switch blocks Internet Gateway traffic for a whole VPC or account (with exclusions). Use it in accounts that should never touch the internet. Flow Logs show these drops as `reject-reason = BPA`.
- **For layer-7 or domain filtering**, neither SG nor NACL helps: use **AWS Network Firewall** (stateful, Suricata rules, domain lists) or **AWS WAF**.

---

## 4. 🗺️ Architecture diagram

### 4a. ShopFast NACLs per tier

```mermaid
flowchart TB
  subgraph PUB["Public subnets 10.0.0.0/22 · nacl-public"]
    ALB["ALB"]
  end
  subgraph APP["App subnets 10.0.16.0/20, .32/20, .48/20 · nacl-app"]
    ECS["ECS tasks"]
  end
  subgraph DATA["Data subnets 10.0.64.0/22 · nacl-data"]
    DB[("Aurora / ElastiCache")]
  end
  NET["Internet"] -->|"in: 443 ✅ · bad CIDR 203.0.113.0/24 ❌ (rule 50)"| ALB
  ALB -->|"in: 8080 from 10.0.0.0/22"| ECS
  ECS -->|"in: 5432, 6379 from 10.0.16.0/20 etc."| DB
  DB -->|"out: 1024-65535 to app CIDRs only"| ECS
```

### 4b. The reply that was dropped

```
 REQUEST  app 10.0.16.25:49152 ──► db 10.0.64.10:5432
          nacl-data INBOUND  rule 100: TCP 5432 from 10.0.16.0/20  ALLOW ✅

 REPLY    db 10.0.64.10:5432 ──► app 10.0.16.25:49152
          nacl-data OUTBOUND rule 100: TCP 5432 to 10.0.16.0/20    (dst port is 49152, no match)
                             rule *  : ALL                       DENY ❌   ← checkout timeouts
 FIX      nacl-data OUTBOUND rule 100: TCP 1024-65535 to 10.0.16.0/20 ALLOW ✅
```

---

## 5. ⚖️ When to use / when NOT to use

| Use a custom NACL when… | Don't use a NACL (use something else) when… |
|---|---|
| You must **deny** an IP range quickly (scraper, attack) | You want per-workload access → **security groups** |
| You want a second, independent wall around **data** subnets | Sources change IPs (ECS, Auto Scaling) → SG referencing |
| Compliance asks for subnet-level controls (PCI zone) | You need many rules (> 20–40) → SGs, WAF, Network Firewall |
| Blocking a whole subnet from talking to another subnet | You want to block HTTP paths, bots, countries → **AWS WAF** |
| | You want to block all internet access for an account → **VPC Block Public Access** |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **VPC → Network ACLs → Create.** Name `shopfast-data-nacl`, VPC `shopfast-prod`. (It starts as deny-all.)
2. **Inbound rules:** `100 TCP 5432 10.0.16.0/20 ALLOW`, `110 … 10.0.32.0/20`, `120 … 10.0.48.0/20`, then the same for 6379 at 200–220.
3. **Outbound rules:** `100 TCP 1024-65535 10.0.16.0/20 ALLOW`, `110 … 10.0.32.0/20`, `120 … 10.0.48.0/20`.
4. **Subnet associations → Edit** → tick the three data subnets. (A subnet leaves its old NACL automatically.)
5. Test the app **before** you leave for the night. Keep the old association ID to roll back.

### 6b. AWS CLI 🟡

```bash
# Create a custom NACL (starts as deny-all in both directions)
aws ec2 create-network-acl --vpc-id vpc-0prod1111aaaa \
  --tag-specifications 'ResourceType=network-acl,Tags=[{Key=Name,Value=shopfast-data-nacl},{Key=Project,Value=shopfast}]' \
  --query NetworkAcl.NetworkAclId --output text
# Expected: acl-0data1234567890ab

# Inbound: Postgres from app subnet in AZ-a (protocol 6 = TCP)
aws ec2 create-network-acl-entry --network-acl-id acl-0data1234567890ab --ingress --rule-number 100 \
  --protocol 6 --port-range From=5432,To=5432 --cidr-block 10.0.16.0/20 --rule-action allow
# Expected: no output (success)

# Outbound: the REPLY to the app's ephemeral port (the rule people forget)
aws ec2 create-network-acl-entry --network-acl-id acl-0data1234567890ab --egress --rule-number 100 \
  --protocol 6 --port-range From=1024,To=65535 --cidr-block 10.0.16.0/20 --rule-action allow
# Expected: no output (success)

# Emergency: deny a scraper range on the public NACL, BEFORE the allow rules (low number)
aws ec2 create-network-acl-entry --network-acl-id acl-0public123456789a --ingress --rule-number 50 \
  --protocol -1 --cidr-block 203.0.113.0/24 --rule-action deny
# Expected: no output; new connections from 203.0.113.0/24 time out within seconds

# Move a subnet to the new NACL (you need the CURRENT association ID, not the subnet ID)
aws ec2 describe-network-acls --filters Name=association.subnet-id,Values=subnet-0data1a \
  --query 'NetworkAcls[0].Associations[?SubnetId==`subnet-0data1a`].NetworkAclAssociationId' --output text
# Expected: aclassoc-0abc1234def567890
aws ec2 replace-network-acl-association --association-id aclassoc-0abc1234def567890 \
  --network-acl-id acl-0data1234567890ab --query NewAssociationId --output text
# Expected: aclassoc-0new9876fed543210   (save the OLD one to roll back)
```

Lab script with break / fix / deny steps: [code/cli/nacl-lab.sh](code/cli/nacl-lab.sh). Free offline simulator: [code/cli/nacl_check.py](code/cli/nacl_check.py) shows which rule matches a packet and its reply.

```bash
python3 code/cli/nacl_check.py --rules code/cli/sample-data-nacl.json \
  --src 10.0.16.25 --sport 49152 --dst 10.0.64.10 --dport 5432
# Expected:
#   REQUEST  inbound  10.0.16.25:49152 -> 10.0.64.10:5432      matched rule 100  ALLOW
#   REPLY    outbound 10.0.64.10:5432 -> 10.0.16.25:49152      matched rule *    DENY   <- stateless trap: ...
#   ❌ connection times out
```

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) builds a VPC with public / app / data subnets in 3 AZs and one NACL per tier. Data subnets accept only app CIDRs and answer only to app CIDRs. A `blocked_cidrs` list adds deny rules at numbers 10, 11, 12 … on the public NACL. Associations are created only **after** the rules, so no subnet ever sits on an empty (deny-all) NACL.

```hcl
# Every rule comes from one list. Data tier: replies go back to each app subnet only (stateless = explicit).
locals {
  rules = concat(
    # ...public and app rules...
    [for i, c in local.app_cidrs : {
      nacl = "data", egress = true, num = 100 + i, proto = "tcp", action = "allow",
      cidr = c, from = 1024, to = 65535 # 10.0.16.0/20, 10.0.32.0/20, 10.0.48.0/20
    }],
  )
}

resource "aws_network_acl_rule" "this" {
  for_each       = { for r in local.rules : "${r.nacl}-${r.egress ? "out" : "in"}-${r.num}" => r }
  network_acl_id = aws_network_acl.tier[each.value.nacl].id
  egress         = each.value.egress
  rule_number    = each.value.num
  protocol       = each.value.proto
  rule_action    = each.value.action
  cidr_block     = each.value.cidr
  from_port      = each.value.proto == "-1" ? null : each.value.from
  to_port        = each.value.proto == "-1" ? null : each.value.to
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- **Public NACL:** allow 443 (and 80 for redirects) in, ephemeral out; deny list at rules 10–49 for attack ranges.
- **App NACL:** in from public subnets (8080) and ephemeral replies from data and the internet (via NAT); out 443 to the world, 5432/6379 to data CIDRs, ephemeral to public CIDRs.
- **Data NACL:** in only from app CIDRs on 5432/6379; out only ephemeral to app CIDRs. No route and no NACL path to the internet: two locks, not one.
- Keep the **default NACL** unused, or let it allow all and rely on SGs. Don't leave half-edited NACLs around.

### 📈 Scalability & HA
- NACLs are evaluated in the VPC fabric: no throughput cost, no AZ failure mode.
- The real risk is **human**: one wrong rule breaks every ENI in a subnet in every AZ that shares it. Change NACLs through **Terraform with a plan review**, never by hand at night.
- Stay well below 20 rules. If you need more, the design is wrong; move the logic to SGs or WAF.

### 👀 Monitoring & alerts
- **Flow Logs**: an `ACCEPT` on ingress followed by **no** egress record (or `REJECT` egress) for the reply = a NACL return-port problem.
- **CloudTrail → EventBridge** on `CreateNetworkAclEntry`, `ReplaceNetworkAclEntry`, `ReplaceNetworkAclAssociation` → Slack/SNS.
- **Reachability Analyzer** ($0.10 per analysis) names the exact NACL rule that blocks a path.

### 💰 Cost
- NACLs are **free**. The bill comes from outages: ShopFast's 11 PM NACL change cost ~40 minutes of checkout downtime during a sale.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Allowing only the service port outbound (5432 out) | Replies dropped, timeouts | Outbound **1024–65535** to the client CIDR |
| Allowing 32768–60999 only | Replies through **NAT gateway / ELB** (1024–65535) dropped | Use 1024–65535 |
| Deny rule numbered **after** an allow-all | Deny never matches | Deny rules first (low numbers, e.g. 10–49) |
| Expecting a NACL to block traffic between two servers in the **same subnet** | Not filtered at all | Use SGs, or split subnets |
| Creating a custom NACL and associating it before adding rules | Instant outage (deny-all) | Add rules first, associate last |
| Forgetting IPv6 rules on dual-stack subnets | IPv6 clients time out | Add `::/0` (or IPv6 CIDR) rules too |
| Blocking ephemeral **inbound** on private subnets | Yum/dnf, SSM, API calls via NAT fail | Inbound 1024–65535 from `0.0.0.0/0` on app subnets (SGs still protect) |
| Using NACLs as the main firewall with 40 rules | Hard to read, slow changes, outages | SGs for workloads, NACLs for guard rails |

---

## 9. 🧪 Practice lab

[Lab 2 (Medium)](../labs.md#-lab-2-medium-break-and-fix-a-network-acl) puts a custom NACL on the web server's subnet, breaks it on purpose (no return ports), fixes it, then blocks your own IP with a deny rule and shows why rule order matters. Answers in [solutions.md](../solutions.md).

Paper exercise (free, offline): run `nacl_check.py` on [sample-data-nacl.json](code/cli/sample-data-nacl.json), then edit the JSON until both the request and the reply are `ALLOW`.

---

## 10. 🎤 Interview & certification questions

1. **Users reach the web server's port 443, but pages never load. SG is fine. Subnet NACL allows inbound 443. What is missing?** An **outbound** NACL rule for ephemeral ports **1024–65535** to the clients (NACLs are stateless).
2. **You must block 198.51.100.0/24 from your whole VPC immediately. SG or NACL?** **NACL deny** rule with a number lower than the allow rules (or AWS WAF if the traffic is HTTP to an ALB/CloudFront).
3. **A NACL has rule 100 ALLOW all from 0.0.0.0/0 and rule 200 DENY 198.51.100.7/32. Is the IP blocked?** No. Rule 100 matches first.
4. **Two instances in the same subnet can talk even though the NACL denies everything. Why?** NACLs filter traffic **entering and leaving** the subnet, not traffic inside it.
5. **SG vs NACL in one sentence?** SG: stateful, allow-only, per ENI, can reference SGs. NACL: stateless, allow + deny, per subnet, ordered rules, CIDRs only.

---

## 11. 📝 Cheat sheet

- Subnet level · **stateless** · allow + deny · rule numbers 1–32766, **first match wins** · `*` = deny.
- Default NACL: allow all. Custom NACL: deny all.
- Return traffic: **1024–65535** (covers Linux, Windows, ELB, NAT, Lambda).
- Not filtered: same-subnet traffic, Amazon DNS (.2), IMDS, Time Sync.
- 20 (→40) rules per direction · 200 NACLs per VPC · free.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [2.7.3 VPC Flow Logs](../03-vpc-flow-logs/notes.md): the visitor register that tells you which guard said no.
