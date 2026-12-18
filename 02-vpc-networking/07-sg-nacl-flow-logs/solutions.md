# 2.7 Security Groups, NACLs & Flow Logs: Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Check your answers and understand *why* each one is right |

---

## 🟢 Lab 1: Security group chain

### Part A

1. **Yes.** Security groups are **stateful**. The DB's reply belongs to a connection that `sg-db` allowed in, so it is allowed out automatically. Outbound rules only matter for connections the DB **starts** (and it should start none).
2. **No.** `sg-db` allows members of `sg-web`, not "anything in the subnet". Without `sg-web` attached, the new server's ENI is not a member, so its packets are dropped. This is why SG referencing beats CIDR rules.
3. Security groups have **allow rules only**. Use a **NACL deny** rule on the subnet, or an **AWS WAF IP set** for HTTP traffic on an ALB/CloudFront.

### Part B

- **Phone on mobile data times out** because `sg-web` allows `MY_IP/32` only. A timeout (not "connection refused") is the signature of a firewall drop.
- **web → db:6379 times out** although nothing listens on 6379: the SG drops the SYN before the OS could answer "refused". If you allowed 6379 in `sg-db`, you would get an instant "connection refused" instead. That difference tells you whether to debug the **network** or the **app**.
- **Step 6 audit:** `10.0.0.0/16` allows *every* ENI in the VPC, including a hacked CMS container (the incident in [01-security-groups/notes.md](01-security-groups/notes.md)). `sg_audit.py` flags it as MEDIUM.
- **Step 7:** back to `5432 from sg-web`. The rule follows the web tier even when Auto Scaling replaces the instance and its IP changes.

---

## 🟡 Lab 2: Network ACL

### Part A

1. The **reply** is denied by the `*` rule. Outbound rule 100 allows destination **port 5432**, but the reply goes **to the app's ephemeral port 49152**.
2. Minimal fix (keep inbound as it is), replace the three outbound rules with:

   ```json
   "outbound": [
     {"rule": 100, "protocol": "tcp", "from": 1024, "to": 65535, "cidr": "10.0.16.0/20", "action": "allow"},
     {"rule": 110, "protocol": "tcp", "from": 1024, "to": 65535, "cidr": "10.0.32.0/20", "action": "allow"},
     {"rule": 120, "protocol": "tcp", "from": 1024, "to": 65535, "cidr": "10.0.48.0/20", "action": "allow"}
   ]
   ```
   Output: `REQUEST … rule 100 ALLOW`, `REPLY … rule 100 ALLOW`, `✅ connection works`.
   Using `0.0.0.0/0` instead of the app CIDRs also "works", but opens a path for the data tier to answer anyone. Keep the CIDRs tight.
3. `10.0.200.5` matches no inbound rule → `*` DENY. Correct: only the app subnets may reach the data tier.

### Part B

| Step | Why |
|---|---|
| `broken` hangs | Inbound 80 matched rule 100 ✅. The reply (web:80 → laptop:5xxxx) is **outbound**, and the only outbound rule is 443 → `*` DENY. NACLs are stateless. |
| `fix` works | Outbound 1024–65535 covers the laptop's ephemeral port. |
| `deny-late` still works | Rules are read lowest first. Rule 100 (allow your IP on 80) matches before rule 200 (deny your IP). First match wins, the rest is ignored. |
| `deny-first` blocks | Rule 50 (deny) is now first. |
| Step 5 web → db works | The deny matches only `MY_IP/32`. web → db:5432 leaves through outbound rule 110 (1024–65535 includes 5432) and the reply comes in through inbound rule 110 (1024–65535). The db subnet is still on the default NACL (allow all). |

**Production lesson:** emergency deny rules go at **low numbers** (ShopFast uses 10–49), *before* any allow.

---

## 🔴 Lab 3: Flow Logs

### Step 1: the sample file

| Record | Verdict | Why |
|---|---|---|
| `45.155.205.33 → web:22` and `:3389` REJECT ingress | **SG** did its job | A port scan: one source, several admin ports, 1 packet each (SYN only). Nothing to fix; a NACL deny is optional if it continues. |
| `10.0.16.25 → db:6379` REJECT ingress | **SG** (or NACL) | Port 6379 isn't in the DB's SG. Expected if the app shouldn't use Redis on that host. |
| `10.0.32.9 → db:5432` ACCEPT ingress **+** reply REJECT egress | **NACL** | The SG allowed the request; SGs never block replies. The data subnet NACL has no outbound ephemeral rule for `10.0.32.0/20` (the AZ-b app subnet). Classic stateless bug, in one AZ only. |
| NAT ENI `10.0.0.150 → 185.220.101.7:4444` 3.5 GB | **Incident** | `pkt-srcaddr 10.0.17.42` is the real source (an ECS task). Port 4444 + GBs to an unknown IP = exfiltration or crypto-mining. Isolate the task (swap it to a "quarantine" SG with no rules), keep the evidence, rotate credentials. |
| app → S3 via `traffic-path 7` | Good | S3 traffic uses the gateway endpoint (lesson 2.8), not the NAT. |

### Steps 5–7

- `rejects` shows your scan on the **web ENI** and the 6379 attempt on the **DB ENI**. Flow logs are recorded **per ENI**, on both ends when both ends are in your VPC.
- `replies` is empty with a correct NACL. With the Lab 2 `broken` NACL you would see `src=10.0.0.x sport=80 dst=<your IP>` rows: the web server trying to answer and the NACL refusing.
- The alarm fires because each blocked 5432 attempt creates REJECT records (the client retries SYN), and the metric filter counts them.

### Step 9: the 2 TB / 1-year design

`flow_cost.py --gb 2048 --retention-days 365` gives roughly: A $1,485 · B $800 · C $900 · D $945 per month.

Recommended answer:

> **D: ALL → S3 Parquet in the log-archive account, REJECT → CloudWatch Standard.**
> PCI needs 1 year of tamper-proof logs (S3 Object Lock + lifecycle to Glacier IR) and Athena for forensics.
> The ~3% REJECT stream in CloudWatch gives us alarms. B is ~$145/month cheaper but can't alarm and keeps everything in one account.

Also accepted: **B** for a non-regulated workload that only needs 30–90 days of searchable logs and no alarms, as long as you say so.

### 🧹 Cleanup check

`cleanup.sh` prints `✔` for each deleted resource and an empty left-over list. If an SG delete is `skipped`, the instances were still terminating: run `cleanup.sh` again after a minute (it is idempotent).
