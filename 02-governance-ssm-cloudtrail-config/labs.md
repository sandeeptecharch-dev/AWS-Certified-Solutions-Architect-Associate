# 11.2 SSM, CloudTrail & Config: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [README.md](README.md) and the three concept notes; AWS CLI v2 signed in with `aws configure sso`; permission for EC2, IAM, SSM, CloudTrail, S3, AWS Config; the [Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html) for Part B of Lab 1; Python 3 (`pip install boto3` for the live mode of the helpers) |
| **Estimated cost** | Lab 1: 💰 t3.micro (free tier, else ~$0.0112/hour) + public IPv4 $0.005/hour. Lab 2: **$0** if this is your only trail (else $2 per 100,000 events for a second copy) + S3 cents. Lab 3: 💰 ~$0.003 per configuration item + $0.001 per evaluation + $0.002 per Automation step. **Total for a 2-hour session: about $0.10.** |
| **Region** | `ap-south-1` (Mumbai) |

**🎓 Outcomes:** operate a server with no SSH key and no open port, find out who made a risky change and prove it, and let AWS Config catch and fix the change automatically, all on one small, connected story.

> ⚠️ **Cost warning.** Do the three labs in one sitting and run the 🧹 cleanups **in order: Lab 3 → Lab 2 → Lab 1**. The instance and public IP bill per hour; the Config recorder bills for every change until stopped. Set an AWS Budget alert at $5 first.
>
> **Untested:** every script and Terraform file was checked offline only (`shellcheck`, `terraform validate`, Python helpers on sample data). Nothing was run against a live AWS account. Read each script before you run it.

**Lab map (one story, three tools):**

```
 Lab 1 (Systems Manager)              Lab 2 (CloudTrail)                     Lab 3 (AWS Config)
 t3.micro, no key, NO inbound rule    trail + bucket (validated)             recorder (5 types) + 2 rules
   │ Session Manager shell              │ opens port 22 to 0.0.0.0/0  ────────► restricted-ssh: NON_COMPLIANT
   │ Parameter Store                    │ event history: who? from where?      │ remediation: SSM Automation
   │ Run Command + patch scan           │ who_did_it.py                        │ closes port 22
   └► fleet_check.py                    └► validate-logs (after 1 h)           └► timeline + CloudTrail link
          state for all three labs: 01-systems-manager/code/cli/.lab112.env  (tag Project=shopfast-lab112)
```

---

## 🟢 Lab 1 (Easy): A server with no SSH key (Systems Manager)

**Goal:** prove that a server with **no key pair and zero inbound rules** is still fully manageable, and see what Systems Manager needs to reach it.

**Cost:** t3.micro (free tier eligible) + public IPv4 $0.005/hour. Systems Manager features used here are free on EC2.

### Part A: paper (5 minutes)

1. A new instance doesn't appear in Fleet Manager. Name the **three things** a node needs (A-R-N) and one way each can fail.
2. The instance is in a private subnet with **no NAT gateway**. Which three VPC interface endpoints does it need?
3. Your security group has **no inbound rules**. How does Session Manager still give you a shell?

### Part B: build and operate it (CLI)

```bash
cd 01-systems-manager/code/cli
./ssm-lab.sh                                             # VPC, role, t3.micro, parameters, Run Command, patch scan
source .lab112.env
aws ssm start-session --target "$INSTANCE"               # a shell, with no key and no port 22
python3 fleet_check.py --region ap-south-1               # which servers are NOT managed, and why
python3 fleet_check.py --sample sample-fleet.json        # practice on a messy fleet
```

**Steps:**

1. Run `ssm-lab.sh`. Note the **PingStatus**, **AgentVersion** and the patch scan counts it prints.
2. Open a session. Run `whoami`, `curl -s http://169.254.169.254/latest/meta-data/` (what happens, and why? hint: IMDSv2) and `sudo dnf check-update | head`. Exit.
3. In the console, **Session Manager → Session history**: find your session. Is there a transcript? (Not unless preferences enable logging: see the Terraform in `01-systems-manager/code/terraform`.)
4. Read the SecureString without and with decryption:
   `aws ssm get-parameter --name /shopfast/lab/orders-api/PAYMENT_API_KEY` and then add `--with-decryption`. What changes?
5. Run a command on **every instance with the tag** `Project=shopfast-lab112`, 50 % at a time:
   `aws ssm send-command --document-name AWS-RunShellScript --targets Key=tag:Project,Values=shopfast-lab112 --max-concurrency 50% --max-errors 1 --parameters 'commands=["uptime"]'`
6. Run `fleet_check.py --sample sample-fleet.json`. For each row that is not OK, write the fix in one line.

**Expected result:** the instance shows **Online**; you get a shell with no key; parameters are listed (the SecureString shown encrypted, then decrypted); the patch scan shows Installed/Missing counts; `fleet_check.py` lists your lab instance as **OK** or **UNPATCHED**.

### 🧹 Cleanup

Keep everything for Labs 2 and 3. When you are done with all labs: `cd 01-systems-manager/code/cli && ./cleanup.sh` (**last**).

---

## 🟡 Lab 2 (Medium): Who opened port 22? (CloudTrail)

**Goal:** build a production-style trail, make a risky change, and investigate it like a security engineer.

**Cost:** **$0** for the first copy of management events. If you already have a trail (Control Tower, organization trail), this lab's trail is a **second copy: $2 per 100,000 events** (cents for a quiet lab account). The script stops and asks first. S3: cents.

### Part A: paper (5 minutes)

1. Which **3 kinds of events** can CloudTrail log, and which are on by default?
2. You look for `CreateUser` in `ap-south-1` event history and find nothing. Why?
3. What does **log file validation** prove, and how often are digest files written?

### Part B: trail + suspicious change + investigation (CLI)

```bash
cd 02-cloudtrail/code/cli
./cloudtrail-lab.sh                       # bucket + policy, trail, opens port 22, finds the event
# If you already have a trail and accept a paid second copy:  I_ACCEPT_SECOND_COPY=yes ./cloudtrail-lab.sh
python3 who_did_it.py events.json
python3 who_did_it.py sample-cloudtrail-records.json --risky-only
```

**Steps:**

1. Run the script. Read the bucket policy it writes (`.trail-bucket-policy.json`): what does `aws:SourceArn` protect against?
2. When the event appears, read it with `who_did_it.py`. Who? From which IP? Through which tool (`userAgent`)?
3. Find **everything else** your identity did in the last hour:
   `aws cloudtrail lookup-events --lookup-attributes AttributeKey=Username,AttributeValue=<your user or role session> --max-results 20 --query 'Events[].EventName'`
4. Run `who_did_it.py sample-cloudtrail-records.json --risky-only`. Write a 5-line incident timeline for the CISO from it: who, what, when, what was blocked, what was fixed.
5. After 15 minutes: list the log files in S3. Download one, `gunzip` it, and run `who_did_it.py` on it.
6. After **1 hour**: run the `validate-logs` command the script printed. Then (lab bucket only!) download one log file, edit one character, upload it to the same key, and validate again. What does CloudTrail report?

**Expected result:** the `AuthorizeSecurityGroupIngress` event appears in event history within ~5–15 minutes showing your identity and IP; `who_did_it.py` flags it **HIGH: opened to the internet: 0.0.0.0/0:22**; `validate-logs` reports all files valid, then **INVALID: hash value doesn't match** for the edited file.

### 🧹 Cleanup

**Do not close port 22 yet:** Lab 3 needs it. After Lab 3's cleanup: `cd 02-cloudtrail/code/cli && ./cleanup.sh` (deletes the trail and the bucket, all versions; also closes port 22 if it's still open).

---

## 🔴 Lab 3 (Real-world): Catch it, fix it, prove it (AWS Config)

**Goal:** turn on AWS Config cheaply, watch it detect the open port from Lab 2, fix it with an SSM Automation runbook, and build the evidence trail an auditor wants.

**Cost:** a few dozen configuration items × $0.003 + a few evaluations × $0.001 + 2–3 Automation steps × $0.002 + S3 cents. **Well under $0.50.** The recorder keeps billing for changes until the cleanup stops it.

### Part A: paper (5 minutes)

1. Config shows the SG as NON_COMPLIANT. Which service tells you **who** made it so, and how do you jump there from the Config console?
2. Is Config **preventive** or **detective**? Name a preventive control for the same risk.
3. Why record only 5 resource types in this lab, and why record IAM types in only one Region in production?

### Part B: detect → fix → prove (CLI)

```bash
cd 03-aws-config/code/cli
./config-lab.sh                                              # recorder, 2 rules, remediation, timeline
python3 config_report.py report --region ap-south-1 --prefix shopfast-lab112
python3 config_report.py report --sample sample-compliance.json
python3 config_report.py cost --changes-per-day 4000 --resources 3000
```

**Steps:**

1. Run `config-lab.sh`. If it says a recorder already exists, it reuses it (only one per Region): check it records `AWS::EC2::SecurityGroup`.
2. Confirm the lab SG is **NON_COMPLIANT** for `shopfast-lab112-restricted-ssh`. Is it compliant with `required-tags`? Why? (Look at the tags `ssm-lab.sh` set.)
3. The script runs the remediation once by hand. Check: the SG has **no inbound rules** again; the remediation status is `SUCCEEDED`.
4. Re-evaluate: `aws configservice start-config-rules-evaluation --config-rule-names shopfast-lab112-restricted-ssh`. After a few minutes the SG is **COMPLIANT**.
5. In the console, open the SG's **Resource timeline**. Find: the change that opened port 22, the compliance change, the remediation change, and the **CloudTrail events** linked to each.
6. In CloudTrail event history, find `RevokeSecurityGroupIngress`. Which identity made it? (Hint: the remediation role, via SSM.)
7. **Real-world twist:** switch the remediation to **automatic** (`"Automatic": true, "MaximumAutomaticAttempts": 3, "RetryAttemptSeconds": 60` in `put-remediation-configurations`), open port 22 again by hand, and time how long until it closes by itself.
8. Use `config_report.py cost` to estimate ShopFast's bill for 4,000 changes/day and 3,000 resources. Then re-run with 120,000 changes/day (the Fargate ENI storm). What would you change in the recorder?

**Expected result:** NON_COMPLIANT within ~2–6 minutes of the recorder starting; remediation `SUCCEEDED`; SG back to zero inbound rules; rule **COMPLIANT** after re-evaluation; the timeline shows each step with CloudTrail links; in step 7 the port closes automatically within a few minutes.

### 🧹 Cleanup (in this order)

```bash
cd 03-aws-config/code/cli && ./cleanup.sh          # rules, remediation, role; recorder + bucket if the lab made them
cd ../../../02-cloudtrail/code/cli && ./cleanup.sh # trail + bucket
cd ../../../01-systems-manager/code/cli && ./cleanup.sh   # instance, parameters, role, VPC
aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=shopfast-lab112 --query 'ResourceTagMappingList[].ResourceARN'
# Expected: []  (CloudTrail event history keeps your actions for 90 days, at no cost: that's the point)
```

---

**Answers:** [solutions.md](solutions.md) · **Revision:** [cheatsheet.md](cheatsheet.md)
