# 11.5 Inspector & GuardDuty: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [README.md](README.md) and both concept notes; AWS CLI v2 signed in with `aws configure sso`; Python 3 with pip; `zip`; Docker is optional (Lab 1). Permissions for Inspector, GuardDuty, ECR, Lambda, IAM, EC2, SNS, EventBridge |
| **Estimated cost** | Inside the free trials (Inspector 15 days, GuardDuty 30 days): **a few cents** for the t3.micro and its disk. After the trials: see the cost warning |
| **Region** | `ap-south-1` (Mumbai) |
| **Learning outcomes** | Find and fix a vulnerable library, get an alert for the serious threats only, contain a hacked server, and connect the threat to the open door |

> ⚠️ **Cost warning. Use a small personal lab account.**
> - Inspector bills per resource **in the whole account**: every Lambda function used in the last 90 days ($0.0005/hour each), not only the lab one.
> - GuardDuty bills by the activity of the whole account. In a busy account that can be hundreds of dollars per month after the trial.
> - Both keep billing until you switch them off. Run the 🧹 cleanups **in order: Labs 2 and 3 first, then Lab 1**. Set an AWS Budget alert at $5 first.
>
> **Untested:** all scripts were checked offline only (`shellcheck`, request parameters checked against the AWS service definitions, Python on sample data). Nothing ran on a live account. Read each script before you run it.

**Lab map (one story):**

```
 Lab 1 Inspector                 Lab 2 GuardDuty                  Lab 3 Both
 old library in a Lambda    →    detector + sample findings   →   one REAL finding (safe test domain)
 find it, rank it, fix it        only severity ≥ 7 emails you     isolate, keep evidence, find the open door
        tag on everything: Project=shopfast-lab115
```

---

## 🟢 Lab 1 (Easy): Find the weak locks (Inspector)

**Goal:** see a vulnerability appear, decide how urgent it is, fix it, and watch it close by itself.

### Part A: no AWS needed (10 minutes)

```bash
cd 01-amazon-inspector/code/cli
python3 inspector_triage.py rank --file sample-inspector-findings.json
```

1. Which finding do you fix first, and why?
2. `CVE-2023-38545` is Critical (9.8) but is only P3. Why? What would you do with that image?
3. `CVE-2023-44487` appears twice, once as P1 and once as P3. What is the difference?

### Part B: on AWS (20 minutes + waiting)

1. Run the lab script. It notes what was already on, so the cleanup only undoes its own changes:

```bash
./inspector-lab.sh
```

2. Wait about 5 to 15 minutes, then list and rank the findings:

```bash
./list-findings.sh
```

3. Fix the function: ship current libraries.

```bash
source .lab115.env
WORK=$(mktemp -d)
python3 -m pip install --quiet --no-deps --target "$WORK/pkg" --upgrade requests urllib3
printf 'def handler(event, context):\n    return "fixed"\n' > "$WORK/pkg/app.py"
(cd "$WORK/pkg" && zip -qr ../fixed.zip .)
aws lambda update-function-code --region "$AWS_REGION" --function-name "$FUNC" \
  --zip-file "fileb://$WORK/fixed.zip" --query LastUpdateStatus --output text
# Expected: InProgress (or Successful)
```

4. Wait a few minutes and run `./list-findings.sh` again.

**Expected result:** step 2 lists several findings for the function (for example `CVE-2018-18074` in requests 2.19.1) and, if you had Docker, many for the 2021 image. After step 4 the function's findings are gone from the active list. The image's findings stay: nobody rebuilt it.

### 🧹 Cleanup

Run it **after** Labs 2 and 3:

```bash
cd 01-amazon-inspector/code/cli && ./cleanup.sh
```

---

## 🟡 Lab 2 (Medium): Make the watchman call you (GuardDuty)

**Goal:** turn GuardDuty on and receive an email for serious findings only.

### Part A: no AWS needed (10 minutes)

```bash
cd 02-amazon-guardduty/code/cli
python3 guardduty_triage.py list --file sample-guardduty-findings.json
```

1. Which two findings need action now, and what is the first step for each?
2. SSH brute force was seen **412 times** but is Low. Why? When would it be High?
3. Which finding can you ignore, and how do you know?

### Part B: on AWS (15 minutes)

1. Start the lab with your email address. **Confirm the subscription** when the script asks:

```bash
./guardduty-lab.sh you@example.com
```

2. List what GuardDuty created:

```bash
./list-findings.sh
```

3. Count the emails and compare them with the list. Then look at the price of what you switched on: console → **GuardDuty → Usage**.

**Expected result:** 5 findings marked `[SAMPLE]`, and emails only for those with severity 7 or higher: the mining finding, the stolen credentials and the attack sequence. The brute force and the CloudTrail finding are in the list but send no email.

> 💡 The email is raw JSON. The [Terraform version](02-amazon-guardduty/code/terraform/) uses an input transformer to send one readable sentence.

### 🧹 Cleanup

Keep everything for Lab 3. If you stop here: `cd 02-amazon-guardduty/code/cli && ./cleanup.sh`

---

## 🔴 Lab 3 (Real-world): Contain a hacked server (both)

**Goal:** play the 3 AM incident. Get a real finding, contain the server without losing evidence, then find out how the attacker got in.

> **Is this safe?** Yes. The server asks for `guarddutyc2activityb.com`, a test domain that AWS documents for this finding type. The VPC has no internet gateway, so nothing leaves it. In a company account, **tell the security team first**: they will get an alert.

### Steps

1. Create the private VPC and the "hacked" `order-export` server 💰 (t3.micro ~$0.0112/hour if the free tier does not cover it):

```bash
cd 02-amazon-guardduty/code/cli
./real-finding-lab.sh
```

2. Wait 15 to 60 minutes. While you wait, answer: *what would you do first at 3 AM, and what must you not do?*
3. Look for `Backdoor:EC2/C&CActivity.B!DNS`, this time without `[SAMPLE]`:

```bash
./list-findings.sh
```

4. Contain it:

```bash
source .lab115.env
./isolate-instance.sh "$INSTANCE"
```

5. Prove it:

```bash
aws ec2 describe-instances --region "$AWS_REGION" --instance-ids "$INSTANCE" \
  --query 'Reservations[0].Instances[0].[State.Name,SecurityGroups[0].GroupName,Tags[?Key==`SecurityStatus`]|[0].Value]' --output text
# Expected: stopped (or stopping)   shopfast-lab115-quarantine   quarantined
```

6. Find the open door. The sample files contain the full ShopFast incident:

```bash
python3 guardduty_triage.py correlate --file sample-guardduty-findings.json \
  --inspector ../../../01-amazon-inspector/code/cli/sample-inspector-findings.json
```

7. Write a 5-line incident report: **what happened, when, how they got in, what you did, what changes so it cannot happen again.**

**Expected result:** a High finding on your instance; the instance stopped, in the quarantine group, with a snapshot as evidence; and the link between the mining finding and the 20-day-old Log4j hole.

### 🧹 Cleanup (order matters)

```bash
./cleanup.sh                                            # Labs 2 and 3: server, snapshot, VPC, alert, detector
cd ../../../01-amazon-inspector/code/cli && ./cleanup.sh # Lab 1: function, repository, Inspector
```

Check that both services are as you want them:

```bash
aws guardduty list-detectors --region ap-south-1
# Expected: {"DetectorIds": []}  (or your own detector, if you had one before)
aws inspector2 batch-get-account-status --region ap-south-1 --query 'accounts[0].state.status' --output text
# Expected: DISABLED  (or ENABLED, if it was on before)
```

---

## 🏁 Challenge

Deploy [the GuardDuty Terraform](02-amazon-guardduty/code/terraform/) with `responder_dry_run = true` and your lab VPC in `quarantine_vpc_ids`. Run Lab 3 again, but do not isolate by hand. Read the responder's log group: what would it have done, and why?
