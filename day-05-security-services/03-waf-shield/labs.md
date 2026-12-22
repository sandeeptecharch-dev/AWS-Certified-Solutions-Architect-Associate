# 11.3 WAF & Shield: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [README.md](README.md) and both concept notes; AWS CLI v2 signed in with `aws configure sso`; permissions for EC2, ELB, WAFv2, CloudWatch Logs and (read-only) Shield; `python3`, `curl`, `openssl` |
| **Estimated cost** | 💰 **About $0.05 per hour** for all three labs together: ALB $0.0239/h + 2 public IPv4 $0.01/h + WAF ~$0.014/h ($0.01/h from 1 Feb 2027). **Two hours ≈ $0.10. Forgotten for a month ≈ $35** |
| **Region** | `ap-south-1` (Mumbai) |

**🎓 Outcomes:** run a web ACL in Count and Block, fix a false positive, stop a login flood, close an origin back door, and make a Shield Advanced decision.

> ⚠️ **Cost warning.** The ALB and web ACL bill **every hour**, even with no traffic. Do the labs in one sitting, then run the 🧹 cleanup. Set an AWS Budget alert at $5 first.
> 🛑 **Do not subscribe to Shield Advanced.** It is $3,000/month for one year. No lab needs it.
> 🚫 **Attack only your own lab ALB.** `attack-sim.sh` takes its target from the lab's state file. Real DDoS tests need an AWS-approved partner.
>
> **Untested on live AWS:** scripts were checked with `shellcheck` and a dry run against a local AWS mock. Read each script before you run it.

**Lab map (one ALB, three stories):**

```
 Lab 1 (Easy)                Lab 2 (Medium)                    Lab 3 (Real-world)
 build ALB + web ACL         photo upload blocked by mistake   attacker calls the ALB directly
 Count → Block               → label fix                       → secret header, 403
 attack-sim.sh               login flood → 429                 edge audit + Shield decision
      state for all labs: 01-aws-waf/code/cli/.lab113.env   (tag Project=shopfast-lab113)
```

---

## 🟢 Lab 1 (Easy): The guard's first day, Count then Block

**Goal:** see the same attacks pass in Count mode and stop in Block mode.

**Cost:** about $0.05 per hour, starting now.

### Part A: paper (5 minutes)

1. Your security group allows port 443 from anywhere. Why can't it stop `id=1' OR '1'='1'`?
2. Two rules match a request: priority 10 is **Count**, priority 20 is **Block**. What happens?
3. You protect a CloudFront distribution. In which Region do you create the web ACL?

### Part B: build and attack (CLI)

```bash
cd 01-aws-waf/code/cli
./waf-lab.sh                 # VPC, ALB, web ACL in COUNT mode, logs (about 5 minutes)
./attack-sim.sh              # 9 requests: 2 normal, 7 suspicious
./waf-mode.sh block          # the guard starts working
sleep 60
./attack-sim.sh              # compare
```

**Steps:**

1. Run `waf-lab.sh`. Note how many **WCU** the rules need.
2. Run `attack-sim.sh` in Count mode. Write down the status codes.
3. Switch to Block, wait a minute, run it again.
4. In the console open **WAF & Shield → Protection packs (web ACLs) → shopfast-lab113 → Sampled requests**. Find the SQL injection request. Which rule matched?

**Expected result:** Count mode: every line shows **200**. Block mode: the 2 normal requests still show **200**; the attacks show **403**. The 12 KB photo upload **also** shows 403. That one is a mistake, and Lab 2 fixes it.

### 🧹 Cleanup

Keep everything for Labs 2 and 3. Stopping here? Run `./cleanup.sh` in `01-aws-waf/code/cli`.

---

## 🟡 Lab 2 (Medium): Fix a false positive, stop a login flood

**Goal:** use logs to find a rule that hurts real customers, fix it without opening a hole, then stop password guessing.

**Cost:** same ALB and web ACL. The extra rule adds about $0.0014 per hour.

### Part A: read the evidence (offline, free)

```bash
python3 waf_log_report.py sample-waf-logs.jsonl
```

1. Which rule looks like a **false positive**? What in the report tells you?
2. Which two clients look like real attackers?
3. Why is it dangerous to fix this by removing the whole core rule set?

### Part B: fix and flood (CLI)

```bash
./waf-mode.sh block --fix-uploads      # big bodies allowed ONLY on /api/reviews/photos
sleep 60
./attack-sim.sh                        # look at the last two lines
./attack-sim.sh login                  # 200 login attempts in about 40 seconds

# Your own logs (they arrive after a few minutes)
aws logs filter-log-events --region ap-south-1 --log-group-name aws-waf-logs-shopfast-lab113 > waf-logs.json
python3 waf_log_report.py waf-logs.json
```

**Steps:**

1. Run `python3 rules.py --mode block --fix-uploads`. Find the override and the label rule.
2. Apply the fix and test. Which upload passes, which one is still blocked?
3. Run the login flood. How many requests passed before WAF reacted? Why not exactly 50?
4. Build the report from your own logs. Which rule blocked the most?
5. Compare prices: `python3 waf_cost.py --acls 1 --rules 10 --resources 30 --requests 3`. Why does this team pay more from February 2027? What would you change?

**Expected result:** the photo upload returns **200**, the 12 KB checkout body still **403**. The login flood shows a mix of **200** and **429** (if you see only 200, run it again at once: WAF needs a few seconds to notice). The report names `rate-limit-login` for `/login`.

### 🧹 Cleanup

Keep everything for Lab 3. Stopping here? Run `./cleanup.sh`.

---

## 🔴 Lab 3 (Real-world): DDoS game day, close the back door

**Goal:** play the second Diwali outage: the attacker skips CloudFront. Lock the origin, audit the edge, and decide on Shield Advanced.

**Cost:** nothing extra. `curl` plays the role of CloudFront, so there is no distribution to create.

### Part A: paper (10 minutes)

1. Match each attack to the service that stops it: **(a)** SYN flood, **(b)** DNS reflection, **(c)** 5,000 IPs each sending 20 `GET /search` per minute, **(d)** one IP sending 3,000 `POST /login` in 5 minutes.
2. An ALB allows only the CloudFront prefix list. How can an attacker still reach it?
3. Order these origin locks from strongest to weakest: prefix list only, VPC origins, prefix list + secret header.

### Part B: attack and lock (CLI)

```bash
cd ../../../02-aws-shield/code/cli
source ../../../01-aws-waf/code/cli/.lab113.env
curl -s "http://$ALB_DNS/"                              # attacker: straight to the ALB. It answers!
./origin-lock.sh lock                                   # secret header + default 403
curl -s "http://$ALB_DNS/"                              # attacker again
curl -s -H "X-Origin-Verify: wrong-guess" "http://$ALB_DNS/"   # attacker guesses
./shield-status.sh                                      # read-only: what does Shield see?
python3 edge_audit.py --sample sample-edge.json         # ShopFast's messy edge
python3 edge_audit.py --region ap-south-1               # your account (needs: pip install boto3)
python3 shield_decision.py --cloudfront-tb 60 --alb-tb 4 --waf-bill 634 --attack-cost 9000
```

**Steps:**

1. Call the ALB directly before and after the lock.
2. The script creates the header rule **before** it changes the default action. What would happen in the other order?
3. For each finding in `sample-edge.json`, write the fix in one line. Which one do you fix first?
4. Run `edge_audit.py` on your account. Why is there no finding for the lab ALB, although it is internet-facing?
5. **Write a one-page runbook** for the first 15 minutes of an attack: who does what, which dashboard, which command.
6. **Decide:** use `shield_decision.py` with your own numbers. Recommend Shield Advanced, yes or no, in 5 lines to a finance manager.

**Expected result:** before the lock: `hello from the origin`. After: `Direct access denied` (403), also for a wrong header. The script's own test shows 403 without and 200 with the header. `shield-status.sh` prints `INACTIVE`. The sample audit shows 4 findings, 2 of them HIGH.

### 🧹 Cleanup (removes all three labs)

```bash
cd ../../../01-aws-waf/code/cli && ./cleanup.sh
aws resourcegroupstaggingapi get-resources --region ap-south-1 --tag-filters Key=Project,Values=shopfast-lab113 \
  --query 'ResourceTagMappingList[].ResourceARN'
# Expected: []  (deleted resources can stay in this list for a while; the console shows the truth)
aws shield get-subscription-state --region us-east-1
# Expected: INACTIVE
```

---

**Answers:** [solutions.md](solutions.md) · **Revision:** [cheatsheet.md](cheatsheet.md)
