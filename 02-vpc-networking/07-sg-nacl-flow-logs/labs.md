# 2.7 Security Groups, NACLs & Flow Logs: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [README.md](README.md) and the three concept notes; AWS CLI v2 signed in with `aws configure sso`; permission to create VPC, EC2, IAM role, CloudWatch Logs resources; `curl`; Python 3 (+ `boto3` for `sg_audit.py`); Terraform ≥ 1.10 (optional) |
| **Estimated cost** | SGs and NACLs: **free**. Lab 1–3 share 2 × `t3.micro` (**free tier**, else ~$0.0112/hour each in Mumbai) + 1 public IPv4 ($0.005/hour) ≈ **$0.03/hour**. Lab 3 flow logs: a few MB at $0.67/GB = **< $0.10**. Total for a 2-hour session: **under $0.20** (or near zero on the free tier). |
| **Region** | `ap-south-1` (Mumbai) |

**🎓 Outcomes:** build an SG chain with SG referencing, prove "stateful" with a real reply, break and fix a stateless NACL, show that rule order matters, and find a port scan and a blocked DB call in Flow Logs.

> ⚠️ **Cost warning.** The two EC2 instances and the public IPv4 address bill **per hour** until you delete them. Do all three labs in one sitting, then run the 🧹 Cleanup at the end of Lab 3 (it removes everything from Labs 1–3). Set an [AWS Budget](https://console.aws.amazon.com/billing/home#/budgets) alert at $5 first.
>
> **Untested:** every script and Terraform file was checked offline only (`shellcheck`, `py_compile`, sample-data runs, `terraform validate`). Nothing was run against a live AWS account. Read each script before you run it.

**Lab map** (all three labs use the same small VPC):

```
 your laptop (MY_IP)
      │ HTTP 80
      ▼
 ┌──────────── shopfast-lab27-vpc 10.0.0.0/16 ───────────────────────────────┐
 │  public subnet 10.0.0.0/24 (route to IGW)    data subnet 10.0.64.0/24     │
 │  ┌─────────────────────────┐   5432          ┌──────────────────────────┐ │
 │  │ web  t3.micro, public IP│ ──────────────► │ db  t3.micro 10.0.64.10  │ │
 │  │ sg-web: 80 from MY_IP   │                 │ sg-db: 5432 from sg-web  │ │
 │  └─────────────────────────┘                 │ no outbound rules        │ │
 │   Lab 2 puts a custom NACL here              └──────────────────────────┘ │
 │   Lab 3 turns on Flow Logs for the whole VPC                              │
 └───────────────────────────────────────────────────────────────────────────┘
```

---

## 🟢 Lab 1 (Easy): Build the security group chain

**Goal:** a web server and a fake database. The database accepts 5432 **only** from members of `sg-web`, and has **no outbound rules**, yet replies still work (stateful).

**Cost:** 💰 ~$0.03/hour while the instances run (free tier: $0).

### Part A: paper (5 minutes, free)

1. `sg-db` has inbound `5432 from sg-web` and **no outbound rules**. Will the web server get the query result back? Why?
2. A new web server starts in the same subnet but someone forgot to attach `sg-web`. Can it reach the DB?
3. Why can't you block one bad IP with a security group?

### Part B: build and test (CLI)

```bash
cd 01-security-groups/code/cli
./create-sg-lab.sh                 # VPC, IGW, 2 subnets, sg-web, sg-db, SSM role, 2 x t3.micro (≈ 3 minutes)
source .lab27.env
curl -m 5 http://$WEB_PUBLIC_IP/   # from your laptop (wait ~1 minute for boot)
./test-from-web.sh                 # web -> db:5432 via SSM Run Command (no SSH)
./test-from-web.sh 6379            # web -> db:6379 (not allowed in sg-db)
```

**Steps:**

1. Run `create-sg-lab.sh`. Note the two SG IDs and the web server's public IP.
2. Open **EC2 → Security groups → `shopfast-lab27-db-sg`**. Inbound: one rule, source = `sg-…` (the web SG). Outbound: **empty**.
3. `curl` the web server from your laptop. Then try from a phone on mobile data (a different IP).
4. Run `./test-from-web.sh` (5432) and `./test-from-web.sh 6379`.
5. **Break it:** remove the SG reference and test again:
   ```bash
   aws ec2 revoke-security-group-ingress --group-id $SG_DB --ip-permissions \
     "IpProtocol=tcp,FromPort=5432,ToPort=5432,UserIdGroupPairs=[{GroupId=$SG_WEB}]"
   ./test-from-web.sh
   ```
6. **Fix it the wrong way** (on purpose), then audit:
   ```bash
   aws ec2 authorize-security-group-ingress --group-id $SG_DB --ip-permissions \
     'IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=10.0.0.0/16,Description="debug"}]'
   python3 sg_audit.py --vpc-id $VPC
   ```
7. **Fix it the right way:** revoke the `10.0.0.0/16` rule and add back `5432 from $SG_WEB`. Run `sg_audit.py` and `test-from-web.sh` again.

**✅ Expected result:**

| Test | Expected |
|---|---|
| Laptop → web:80 | `ShopFast web OK (lab 2.7)` |
| Phone on mobile data → web:80 | Times out (only `MY_IP/32` is allowed) |
| web → db:5432 | `fake orders DB answering on 5432 (lab 2.7)` |
| web → db:6379 | `TIMEOUT: no answer …` (dropped by sg-db, not "connection refused") |
| After step 5 | 5432 times out too |
| `sg_audit.py` after step 6 | `🟡 MEDIUM … tcp/5432-5432 open to wide range 10.0.0.0/16` |
| After step 7 | 5432 works again; the MEDIUM finding is gone |

🧹 **Cleanup:** keep the lab running for Labs 2 and 3. If you stop here: `./cleanup.sh`.

---

## 🟡 Lab 2 (Medium): Break and fix a network ACL

**Goal:** feel "stateless" by breaking a NACL on purpose, fix it with ephemeral ports, then prove that rule order (first match wins) decides a deny.

**Cost:** NACLs are free (the Lab 1 instances keep running).

### Part A: offline simulator (10 minutes, free)

```bash
cd 02-network-acls/code/cli
python3 nacl_check.py --rules sample-data-nacl.json --src 10.0.16.25 --sport 49152 --dst 10.0.64.10 --dport 5432
```

1. Read the output. Which packet is denied, and by which rule?
2. Edit `sample-data-nacl.json` so the connection works. Use as few rules as possible and keep the data tier closed to everything except the app subnets.
3. Bonus: add a request from `10.0.200.5` (not an app subnet). It must stay **denied**.

### Part B: break and fix on AWS (CLI)

```bash
cd 02-network-acls/code/cli
./nacl-lab.sh broken      # custom NACL on the public subnet: inbound 80 from you, NO outbound ephemeral
curl -m 5 http://$WEB_PUBLIC_IP/
./nacl-lab.sh show
./nacl-lab.sh fix         # + outbound 1024-65535
curl -m 5 http://$WEB_PUBLIC_IP/
./nacl-lab.sh deny-late   # DENY your IP at rule 200
curl -m 5 http://$WEB_PUBLIC_IP/
./nacl-lab.sh deny-first  # DENY your IP at rule 50
curl -m 5 http://$WEB_PUBLIC_IP/
```

**Steps:**

1. Run `broken`, then `curl`. Look at the rules with `show`: inbound 80 is allowed, so why does it hang?
2. Run `fix`, then `curl`.
3. Run `deny-late`, then `curl`. Explain the result using rule numbers.
4. Run `deny-first`, then `curl`.
5. While the deny is active, run `../../01-security-groups/code/cli/test-from-web.sh`. Does web → db still work? Why?
6. **Keep the NACL** in the `deny-first` state if you want Lab 3 to record NACL rejects too, otherwise run `./nacl-lab.sh restore` now.

**✅ Expected result:**

| After | `curl` from your laptop |
|---|---|
| `broken` | Times out (request allowed in, **reply** has no outbound rule) |
| `fix` | `ShopFast web OK (lab 2.7)` |
| `deny-late` (rule 200) | Still works: rule 100 (allow) matches first |
| `deny-first` (rule 50) | Times out: rule 50 (deny) matches first |
| Step 5 (web → db) | Works: the deny is only for your laptop's IP, and the outbound ephemeral rule covers 5432 |

🧹 **Cleanup:** `./nacl-lab.sh restore` (or let the final `cleanup.sh` do it).

---

## 🔴 Lab 3 (Real-world): Find the attacker in Flow Logs

**Scenario:** the security team says "someone is scanning ShopFast, and something tried our Redis port". Prove it with evidence, and set up an alarm so next time you hear about it first.

**Cost:** 💰 a few MB of logs at $0.67/GB + Logs Insights at $0.0067/GB scanned: **< $0.10**. The log group keeps data for 1 day.

```bash
cd 03-vpc-flow-logs/code/cli
python3 flow_log_explain.py sample-flow-records.txt   # warm-up, offline and free
./enable-flow-logs.sh                                 # role + log group + VPC flow log + metric filter + alarm
./make-noise.sh                                       # HTTP, a mini port scan, web->db 5432 and 6379
# ⏳ wait 5-10 minutes for delivery
./run-insights.sh                                     # rejects, top talkers, dropped replies
```

**Steps:**

1. **Warm-up (free):** run `flow_log_explain.py` on the sample file. For each REJECT, write down: SG or NACL? Which ENI? Is anything suspicious?
2. Run `enable-flow-logs.sh`. In **VPC → Your VPCs → Flow logs**, the status is **Active**.
3. Run `make-noise.sh`. Then wait. (Flow logs are not real-time.)
4. Open **CloudWatch → Log groups → `/shopfast/lab27/vpc-flow`**. Find one log stream per ENI. Open the web ENI's stream and find your laptop's port-22 attempt.
5. Run `run-insights.sh`. Match each row to an action from step 3.
6. In **CloudWatch Logs Insights**, paste query (c) from [queries.md](03-vpc-flow-logs/code/cli/queries.md). If you left the Lab 2 NACL in `broken` state, you will see dropped replies here.
7. **Trigger the alarm.** The metric filter watches REJECTs to port **5432**. Remove `5432 from sg-web` from `sg-db` (Lab 1 step 5), run `../../01-security-groups/code/cli/test-from-web.sh` 3 times, wait 5–10 minutes, and watch **CloudWatch → Alarms → `shopfast-lab27-db-port-rejects`**. Put the rule back afterwards.
8. Pipe the real records through the explainer:
   ```bash
   aws logs filter-log-events --log-group-name /shopfast/lab27/vpc-flow --query 'events[].message' \
     --output text | tr '\t' '\n' | python3 flow_log_explain.py -
   ```
9. **Paper design (free):** ShopFast prod writes ~2 TB of flow logs a month and must keep them 1 year for PCI. Run `python3 flow_cost.py --gb 2048 --retention-days 365` and pick a design. Justify it in 3 lines.

**✅ Expected result:**

| Check | Expected |
|---|---|
| Flow log status | `Active`, `DeliverLogsStatus = SUCCESS` |
| `rejects` query | Your IP on ports 22, 3389, 5432 to the web ENI (`ingress`); `10.0.0.x → 10.0.64.10:6379` on the DB ENI |
| `talkers` query | Your IP ↔ web on 80; web ↔ db on 5432; web ↔ AWS (SSM, 443) |
| `replies` query | Empty, unless the Lab 2 NACL is in `broken` state |
| Alarm (step 7) | `In alarm` within ~10 minutes |
| Step 9 | A design with numbers and a reason (see solutions) |

### 🧹 Cleanup (removes Labs 1, 2 and 3)

```bash
cd 01-security-groups/code/cli
./cleanup.sh
```

**Expected:** a list of `✔` lines, then an empty "left-over check". Also check **EC2 → Instances** (none running with `shopfast-lab27`) and **CloudWatch → Log groups** (no `/shopfast/lab27/vpc-flow`).

**Terraform alternative (free resources except flow log data):** each concept folder has `code/terraform/`. `terraform apply` then `terraform destroy` the same day. The flow logs bucket must be emptied before `destroy`.
