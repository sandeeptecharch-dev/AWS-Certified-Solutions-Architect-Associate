# 11.4 Network Firewall & Firewall Manager: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [README.md](README.md) and both concept notes; Python 3. Labs 2 and 3 also need AWS CLI v2 signed in with `aws configure sso`, and permission for Network Firewall, EC2, IAM, SSM and CloudWatch Logs |
| **Estimated cost** | Lab 1: **$0**, no AWS account. Lab 2: **$0** (rule groups and policies have no hourly price). Lab 3: 💰 **about $0.41 per hour**, plan for **$1** |
| **Region** | `ap-south-1` (Mumbai) |

**🎓 Outcomes:** decide by hand what a firewall would do, build a real default-deny policy, and prove it on a live server by trying to break out.

> 💰 **Cost warning for Lab 3.** The firewall endpoint bills **$0.395 every hour, with or without traffic**, from creation until deletion. Forget it for a month and it is **~$300**. Before you start: set an AWS Budget alert at $5, and a phone timer for 90 minutes.
>
> **Untested on live AWS:** every script was checked offline only (`shellcheck`, sample data, a mock AWS CLI). Read each script before you run it.

```
 Lab 1 (offline)                Lab 2 (free on AWS)              Lab 3 (💰 ~$0.41/hour)
 simulate the poisoned          2 rule groups + 1 policy         VPC + 1 endpoint + 1 t3.micro
 npm package, read alerts,      Firewall Manager                 try to break out,
 compare costs                  readiness check                  read the alerts
                                tag Project=shopfast-lab114, state in .lab114.env
```

---

## 🟢 Lab 1 (Easy): Be the firewall (offline)

**Goal:** understand rule order and allow lists before you pay for anything. **Cost:** $0.

### Part A: paper (5 minutes)

ShopFast's rule order is: 100 baseline-deny → 200 east-west-allow → 300 egress-domains → default drop.
What happens to each connection, and at which step?

1. `orders-api` (prod) → `api.razorpay.com`, TCP 443
2. A dev server → the payments API `10.3.16.10`, TCP 443
3. `reviews-service` (prod) → `203.0.113.66`, TCP 4444
4. `email-worker` (prod) → `api.sendgrid.com`, TCP 443 (a real dependency that nobody told you about)

### Part B: check yourself

```bash
cd 01-network-firewall/code/cli
# Run 9 sample connections through the rules
python3 egress_sim.py
# Expected: 4 PASS, 5 DROP, and one PASS with a ⚠️ warning
```

5. Why does the connection with the ⚠️ warning pass? Which two features would stop it?
6. Copy `sample-domains.txt` to `my-domains.txt`, add the missing dependency, and run `python3 egress_sim.py --domains my-domains.txt`. Now 5 pass.

### Part C: read the alert log

```bash
# Who was blocked, going where, by which rule?
python3 alert_report.py sample-alerts.json
# Expected: 10.0.48.77 blocked on 3 targets 🚨, 10.0.16.90 blocked on 1 target 🔎
```

7. Which of the two sources do you isolate, and which one do you call?

### Part D: read a Firewall Manager report

```bash
cd ../../../02-firewall-manager/code/cli
python3 fms_report.py report
# Expected: 4 accounts, 4 violations
```

8. Account `555566667777` shows ✅ and 0 violations. Is it safe?
9. VPC `vpc-0quickcartweb001` has a firewall. Why is it still a violation, and who fixes it?

### Part E: the money

```bash
# Compare designs for 20 VPCs, then price the Firewall Manager plan
python3 ../../../01-network-firewall/code/cli/nfw_cost.py --vpcs 20 --azs 3 --gb 5000
python3 fms_report.py cost --policies 2 --firewall-vpcs 6 --azs 2
# Expected: A $1,341, B $7,764, C $17,626 per month; Firewall Manager plan $3,660 per month
```

10. In the second command, how much of the $3,660 is the Firewall Manager fee?

### 🧹 Cleanup

Delete `my-domains.txt`. Nothing was created on AWS.

---

## 🟡 Lab 2 (Medium): Build the policy for free (AWS)

**Goal:** create real rule groups and a default-deny policy. **Cost:** $0, because no firewall uses them.

**Steps:**

1. Read [`lab-deny.rules`](01-network-firewall/code/cli/lab-deny.rules) and [`lab-domains.txt`](01-network-firewall/code/cli/lab-domains.txt). What would you lose if you deleted the line `.amazonaws.com`?
2. Create the policy:

```bash
cd 01-network-firewall/code/cli
./nfw-lab.sh policy
# Expected: "✅ Policy ready: arn:aws:network-firewall:ap-south-1:<YOUR_ACCOUNT_ID>:firewall-policy/shopfast-lab114-policy"
```

3. Look at what AWS made from your domain list:

```bash
# Show the policy: order, defaults and the two rule groups
aws network-firewall describe-firewall-policy --firewall-policy-name shopfast-lab114-policy --region ap-south-1 \
  --query 'FirewallPolicy.{Order:StatefulEngineOptions.RuleOrder,Default:StatefulDefaultActions,Groups:StatefulRuleGroupReferences}'
# Expected: "Order": "STRICT_ORDER", two default actions, priorities 100 and 300
```

4. Break it on purpose. Copy `.deny.json` to `bad.json`, change `drop udp` to `block udp`, and run a **dry run**:

```bash
# Dry run: AWS checks the rule and creates nothing
aws network-firewall create-rule-group --rule-group-name bad --type STATEFUL --capacity 100 \
  --rule-group file://bad.json --dry-run --region ap-south-1
# Expected: InvalidRequestException that points to the rule
```

5. Prove that you pay nothing:

```bash
# No firewall = no endpoint-hour charge
aws network-firewall list-firewalls --region ap-south-1 --query 'Firewalls[].FirewallName' --output text
# Expected: an empty line
```

6. **Firewall Manager readiness (read-only, free):**

```bash
../../../02-firewall-manager/code/cli/fms-prereq-check.sh
# Expected in a normal student account: several ❌ lines and "Not ready". That's fine, read why.
```

**Expected result:** two rule groups and one policy exist, the bad rule was refused, and no firewall is running.

### 🧹 Cleanup

Going on to Lab 3? Keep everything. Otherwise: `rm -f bad.json && ./cleanup.sh`

---

## 🔴 Lab 3 (Real-world): Try to break out 💰

**Goal:** put the policy in front of a live server, and prove what it blocks. **Cost:** 💰 ~$0.41/hour. The meter starts at step 2 of the script.

```
 t3.micro ──► firewall endpoint ──► internet gateway ──► internet
     ▲                │   ▲                 │
     └────────────────┘   └── edge route ───┘     (replies take the same road back)
```

**Steps:**

1. Build it. Type `yes` when it warns you about the cost:

```bash
./nfw-lab.sh live
# Expected after several minutes: "✅ Live."
```

2. While you wait: write down the **three route tables** and the one route each needs.
3. Try to break out:

```bash
./nfw-lab.sh test
# Expected (http codes can vary, curl_exit matters):
#   1 allowed domain        curl_exit=0
#   2 AWS API               curl_exit=0
#   3 unknown domain        curl_exit=28   (timeout: dropped)
#   4 plain HTTP, port 80   curl_exit=28
#   5 TLS on port 8443      curl_exit=28
#   6 lie in the SNI        anything EXCEPT 28
```

4. Read the evidence. Logs can take a few minutes:

```bash
./nfw-lab.sh logs
# Expected: rows for example.com:443 and for "LAB114 outbound port is not 443"
```

5. Explain test 6 in one sentence. Why is it missing from the log?
6. **Fix an outage.** The marketing team needs `example.com`. Add it in the console: **Rule groups → shopfast-lab114-allow → Edit**. Run `./nfw-lab.sh test` again. Test 3 should now give `curl_exit=0`.
7. **Challenge (paper):** delete the edge route in your mind. Which tests fail, and why?

**Expected result:** allowed domains work, everything else times out, and the log names the server and the rule.

### 🧹 Cleanup (do it NOW, 💰)

```bash
./cleanup.sh
# Expected: "Done." and then an empty line from list-firewalls
```

- If it prints **"The firewall is STILL THERE"**, run it again. The meter is still running.
- Check **VPC → Network Firewall → Firewalls** in the console: the list must be empty.
- Tomorrow, open **Cost Explorer** and filter on Network Firewall. The cost should stop growing.
