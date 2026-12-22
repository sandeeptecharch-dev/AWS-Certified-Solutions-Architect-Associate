# 11.6 Security Hub & Detective: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [notes.md](notes.md); Python 3. For the live parts: AWS CLI v2 signed in with `aws configure sso`, a **sandbox account**, permission for Security Hub, Detective, EventBridge and SNS, and `pip install boto3` |
| **Estimated cost** | **$0 expected** inside the 30-day trials. 💰 Detective bills $2.50 per GB in Mumbai if you leave it on after the trial |
| **Region** | `ap-south-1` (Mumbai) |

**🎓 Outcomes:** find the one server that matters in a list of alerts, let rules handle the noise, and explain an incident from an investigation report.

> ⚠️ **Cost warning.** The dangerous one is **Detective**. If you forget it, it bills for every GB of logs after 30 days. Run 🧹 `./cleanup.sh` the same day, and set an AWS Budget alert at $5 first.
>
> **Not tested live:** the scripts were checked offline only. Read each script before you run it.
>
> The findings in these labs are **made up** and have `[SAMPLE]` in the title. Don't use an account that sends its findings to a real pager.

**Every lab has an offline part.** You can finish all three without an AWS account.

---

## 🟢 Lab 1 (Easy): Which server first?

**Goal:** turn eight findings into one clear decision.

### Part A: offline (10 minutes)

```bash
cd code/cli
python3 triage.py --sample sample-findings.json
```

1. How many findings are there, and on how many resources?
2. Which resource comes first? Which **kinds** of problem does it have?
3. `orders-api` also has a HIGH finding. Why is it not urgent?

### Part B: live

```bash
./securityhub-lab.sh enable      # turns on Security Hub CSPM, with no standards and no paid checks
./securityhub-lab.sh import      # imports the 8 sample findings
./securityhub-lab.sh status      # lists them
```

4. Open the console: **Security Hub CSPM → Findings**. Filter **Title** starts with `[SAMPLE]`, and group by **Resource ID**.
5. Open the credentials finding. Set its workflow status to **Notified** and add a note with your name.

**Expected result:** `import` shows `"Imported": 8, "Failed": 0`. The `image-resizer` instance has four findings. The status change shows in the finding's **History**.

### 🧹 Cleanup

Keep everything for Lab 2. Stopping here? Run `./cleanup.sh`.

---

## 🟡 Lab 2 (Medium): Automate the boring part

**Goal:** rules sort the findings, and one click tells on-call.

### Part A: paper (5 minutes)

1. A rule should suppress LOW findings in dev. Which **two** things must it match?
2. Your EventBridge rule matches every `CRITICAL` finding. Why might one problem send 10 emails?
3. `RecordState` or `Workflow.Status`: which one do **you** change?

### Part B: live

```bash
EMAIL=you@example.com ./securityhub-lab.sh automate    # insight, 2 rules, button, EventBridge, SNS
# Confirm the subscription in your inbox
./securityhub-lab.sh import                            # update the findings so the rules act on them
./securityhub-lab.sh status
```

4. Compare `status` with Lab 1. Which three findings changed, and how?
5. In the console, select the credentials finding → **Actions → Investigate**. Check your email.
6. Open **Insights** and find `shopfast-lab116: open findings by resource`.

**Expected result:** the `orders-api` finding becomes **CRITICAL**, and the two LOW dev findings become **SUPPRESSED**. The email arrives after the button click. It can take a few minutes for the changes to show.

### 🧹 Cleanup

Keep everything for Lab 3, or run `./cleanup.sh`.

---

## 🔴 Lab 3 (Real-world): What did the role do?

**Goal:** write the incident summary your manager needs at 2 AM.

### Part A: offline (15 minutes)

```bash
python3 detective_report.py --sample sample-investigation.json
```

1. **Who, when, from where?** Answer in one sentence.
2. What did the attacker **manage** to do? What did they **fail** to do?
3. The report shows `GetBucketPolicy` on the invoices bucket. Does that prove invoices were stolen? What would?
4. List your first three actions, **in order**.
5. Which single weakness from Lab 1 made it easier to steal the role's credentials?

### Part B: live (optional) 💰

```bash
I_ACCEPT_DETECTIVE_COST=yes ./detective-lab.sh enable       # starts the 30-day trial
# Come back after a few hours: a new graph is almost empty
./detective-lab.sh investigate arn:aws:iam::<YOUR_ACCOUNT_ID>:role/<A_ROLE_YOU_USE>
```

6. Were there any indicators? What does "none" mean on a graph that is one day old?
7. Open **Detective → Usage**. What is the projected monthly cost for your account?

### Part C: cost decision (5 minutes)

ShopFast's staging account produces 200 GB of Detective data a month and has 40 EC2 instances.

```bash
python3 cost_estimate.py --checks 40000 --findings 5000 --ec2 40 --detective-gb 200
```

8. Would you turn on Detective in staging? Give one reason with a number.

**Expected result:** a five-line incident summary: who, when, from where, impact, next steps.

### 🧹 Cleanup (all labs)

```bash
./cleanup.sh
aws detective list-graphs --region ap-south-1      # Expected: "GraphList": []
```

The script deletes only what the labs created. If Security Hub or Detective was already on, it stays on.

> ⚠️ Deleting a Detective graph is permanent. The 30-day trial does not restart if you enable it again.
