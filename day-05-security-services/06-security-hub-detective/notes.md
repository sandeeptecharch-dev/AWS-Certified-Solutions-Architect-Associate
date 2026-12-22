# 11.6 Security Hub & Detective: one complaint board, one detective

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [11.2.2 CloudTrail](../02-governance-ssm-cloudtrail-config/02-cloudtrail/notes.md), [11.2.3 AWS Config](../02-governance-ssm-cloudtrail-config/03-aws-config/notes.md), lesson 11.5 (Inspector and GuardDuty) |
| **Estimated cost** | 💰 Security Hub CSPM: free for 30 days, then **$0.001 per check**. Detective: free for 30 days, then **$2.50 per GB** in Mumbai. Labs: **$0 expected** inside the trials. Prices checked **22 Dec 2026** |
| **Learning outcomes** | Explain what Security Hub collects and what Detective investigates; tell Security Hub, Security Hub CSPM and Essentials apart; triage findings by resource; automate the boring ones; run an investigation; and keep both bills under control |

> ⚠️ The code in this folder was checked offline only: `terraform validate`, `shellcheck`, the Python helpers on sample data, and the lab scripts against a small fake AWS server. Nothing has run on a live AWS account.

---

## 1. 🎯 Why this matters

> **Saturday, 1:40 AM.** ShopFast's `image-resizer` server had four alerts, in four different consoles. GuardDuty: "role credentials used from outside AWS". Inspector: "exploitable image library". Config: "IMDSv1 allowed". CSPM: "port 8080 open to the internet".
> Three teams each saw **one** alert and planned it for Monday. Nobody saw that all four were about **the same server**. The attacker had the whole weekend.

After that, ShopFast sent every finding to **Security Hub** and used **Detective** to investigate. In the next drill, the same pattern reached one on-call engineer in minutes, as one story.

---

## 2. 🧠 Simple analogy

Back to our gated housing society.

| In the society | On AWS |
|---|---|
| CCTV guard: "a stranger is using flat 402's key!" | **GuardDuty** finds threats |
| Lock inspector: "flat 402's lock is a model thieves can open" | **Inspector** finds vulnerabilities |
| Building inspector: "flat 402's window has no grill" | **AWS Config** finds rule violations |
| **One complaint board** in the manager's office, sorted by flat | **Security Hub** collects all of them |
| The **detective** with a year of gate registers and a string board | **Amazon Detective** shows who did what, when, from where |

> 🔑 Remember: **Security Hub answers "what should I fix first?" Detective answers "what really happened?"** Neither one blocks anything.

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Finding:** one security problem reported about one or more resources. It has a title, a severity, a resource and a status.
- **AWS Security Hub:** collects findings from other AWS services and shows them in one place.
- **Amazon Detective:** builds a map of activity from your logs, so you can investigate a finding without writing queries.
- Both are **Regional**. You turn them on in each Region you use.

**The name changed, and it confuses everyone.** There are now three things to know:

| Name today | What it does | Cost |
|---|---|---|
| **Security Hub CSPM** (Cloud Security Posture Management; this was just "Security Hub" until 2025) | Checks your account against standards, and collects findings | Per check |
| **Security Hub**, core plan | New unified console: findings from CSPM, GuardDuty, Inspector and Macie, dashboard, automation, Jira and ServiceNow tickets | **No extra charge** since 16 Dec 2026. You pay for the services that create the findings |
| **Security Hub Essentials** plan | Adds **exposure findings**, attack paths and remediation plans. Includes CSPM checks and Inspector EC2 scanning | Per resource |

> 🎓 In older exam material, "Security Hub" usually means what is now called **Security Hub CSPM**.

### 🟡 Intermediate: Security Hub

- **Standards:** ready-made rulebooks. Start with **FSBP** (AWS Foundational Security Best Practices). Others: CIS AWS Foundations Benchmark, PCI DSS, NIST SP 800-53.
- **Control:** one check in a standard, for example "security groups should not allow unrestricted access to high-risk ports".
- **Security score:** the percentage of enabled controls that pass.
- **Needs AWS Config:** CSPM controls read what Config records. No recording means no useful results. With the Essentials plan, Security Hub manages its own Config recorder.
- **Format:** CSPM uses **ASFF** (AWS Security Finding Format). The new Security Hub uses **OCSF** (Open Cybersecurity Schema Framework), an open standard that other security tools also read.

Two status fields look alike but mean different things:

| Field | Who sets it | Values |
|---|---|---|
| `RecordState` | The service that found the problem | `ACTIVE`, `ARCHIVED` |
| `Workflow.Status` | **You**, while you work on it | `NEW` → `NOTIFIED` → `RESOLVED`, or `SUPPRESSED` (accepted risk) |

- **Insight:** a saved, grouped view, such as "open urgent findings by resource".
- **Automation rule:** changes findings as they arrive, such as "LOW in dev → SUPPRESSED".
- **Custom action:** a button in the console that sends the chosen finding to EventBridge.

### 🟡 Intermediate: Detective

- **Behavior graph:** the linked map of users, roles, IP addresses, instances and findings. One per account per Region; other accounts can join as members.
- **Core data:** CloudTrail events, VPC Flow Logs and GuardDuty findings. **Optional:** EKS audit logs and Security Hub findings.
- Detective reads **its own copy** of CloudTrail and flow logs. You don't have to turn on VPC Flow Logs for it.
- It keeps up to **1 year** of activity, but only **from the day you turn it on**.
- **Finding group:** related findings and resources joined into one incident, mapped to MITRE ATT&CK (a public list of attacker tactics).
- **Investigation:** an automatic check of one **IAM user or role** for signs of compromise. The time window can be 3 hours to 30 days.

An investigation looks for **indicators of compromise**:

| Indicator | Plain meaning |
|---|---|
| Flagged IP address | AWS threat intelligence knows this address |
| Impossible travel | Mumbai at 1:00, another continent at 1:30 |
| New location, network owner or client software | "This role never did that before" |
| Tactics and techniques | API calls that match known attacker steps |
| Related findings and finding groups | Other alerts in the same story |

### 🔴 Advanced

- **How the earlier lessons connect:**

| Source | What it sends to Security Hub CSPM | Used by Detective? |
|---|---|---|
| **GuardDuty** (11.5) | Every finding, within about 5 minutes | ✅ Yes, core data |
| **Inspector** (11.5) | EC2 and ECR vulnerability findings | ✅ In finding groups |
| **AWS Config** (11.2) | Results of **your** managed and custom rules, usually within 5 minutes | Through the optional Security Hub data |
| **CloudTrail** (11.2) | Nothing directly | ✅ Yes, core data |

- Only Config results produced **after** you enable CSPM are sent. Old ones don't appear.
- **Exposure finding (Essentials):** one finding that combines several weaknesses into a possible attack path, such as "reachable from the internet + exploitable + can read sensitive data".
- **Many accounts:** choose a **delegated administrator** (your security account) in AWS Organizations. Use the **same** account for GuardDuty, Security Hub and Detective, so the "Investigate in Detective" links work smoothly.
- **Many Regions:** Security Hub can copy findings to one **home Region**. Detective can't: its data stays in each Region.
- **Automation rules** are created by the administrator account, apply only in their own Region, and run on new and updated findings. Limit: 100 rules in CSPM.
- **Retention:** CSPM deletes active findings after **90 days** without an update, and archived ones after **30 days**. Export to S3 if auditors need more.
- **Also new:** GuardDuty has an AI investigation agent in preview (2026). It is available in 10 Regions, and Mumbai is not one of them.

---

## 4. 🗺️ Architecture diagram

### 4a. From alert to answer

```mermaid
flowchart LR
  GD["GuardDuty<br/>threats"] --> SH
  INS["Inspector<br/>vulnerabilities"] --> SH
  CFG["AWS Config<br/>your rules"] --> SH
  STD["CSPM standards<br/>FSBP, CIS"] --> SH
  SH["Security Hub<br/>one list of findings"] --> AR{"Automation rules"}
  AR -->|"LOW in dev"| SUP["SUPPRESSED"]
  AR -->|"CRITICAL"| EB["EventBridge"]
  EB --> SNS["SNS: on-call"]
  SNS --> CON["Contain<br/>revoke, isolate"]
  CON --> DET["Detective<br/>who, when, from where"]
  CT["CloudTrail"] --> DET
  VPC["VPC flow data"] --> DET
  GD --> DET
  DET --> FIX["Fix the cause,<br/>set RESOLVED"]
```

### 4b. ShopFast's accounts

```
 Management account ── names the delegated administrator ──► Security account (ap-south-1 = home Region)
                                                               ├─ GuardDuty administrator
                                                               ├─ Security Hub administrator + aggregator
                                                               └─ Detective administrator (one graph per Region)
        ┌──────────────────────┬──────────────────────┐
   prod account          staging account          dev account
   all services on       CSPM + GuardDuty         CSPM + GuardDuty
   Detective: YES        Detective: no            Detective: no      ◄── 💰 pay per GB only where it matters
```

---

## 5. ⚖️ When to use / when NOT to use

| Need | Use | Not this |
|---|---|---|
| One list of findings from many services and accounts | **Security Hub** | Four consoles and a spreadsheet |
| "Do we follow FSBP, CIS or PCI DSS?" | **Security Hub CSPM** | Writing every Config rule yourself |
| "Which weaknesses combine into a real attack path?" | **Security Hub Essentials** | Sorting by severity only |
| "What did this role do before and after the alert?" | **Detective** | Reading raw JSON logs at 2 AM |
| **Detect** a threat | **GuardDuty** | Security Hub or Detective: they don't detect threats |
| One simple question: "who opened port 22?" | **CloudTrail** event history | Detective: too much for one event |
| Custom SQL over years of raw logs | **Security Lake + Athena**, or a SIEM (security log analysis tool) | Detective: 1 year, fixed views |
| **Block** traffic or actions | **WAF, Network Firewall, SCPs** | Security Hub or Detective |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. Make sure **AWS Config** is recording ([11.2.3](../02-governance-ssm-cloudtrail-config/03-aws-config/notes.md)).
2. **Security Hub CSPM → Go to Security Hub CSPM:** tick **AWS Foundational Security Best Practices** only → **Enable**.
3. Wait for the first checks, then open **Findings**. Filter `Workflow status = NEW` and group by **Resource ID**.
4. **Detective → Get started → Enable.** 💰 The 30-day trial starts now.
5. Later, open a GuardDuty finding → **Investigate in Detective**, or go to **Detective → Investigations → Run investigation** and paste a role ARN.

### 6b. AWS CLI 🟡

```bash
# Is Security Hub CSPM on in this Region?
aws securityhub describe-hub --region ap-south-1 --query HubArn --output text
# Expected: arn:aws:securityhub:ap-south-1:<YOUR_ACCOUNT_ID>:hub/default   (an error means it is off)

# Turn it on without the default standards (the defaults include the old CIS 1.2.0)
aws securityhub enable-security-hub --region ap-south-1 \
  --no-enable-default-standards --control-finding-generator SECURITY_CONTROL
# Expected: no output

# Turn on one standard: FSBP 💰 $0.001 per check after the trial
aws securityhub batch-enable-standards --region ap-south-1 --standards-subscription-requests \
  StandardsArn=arn:aws:securityhub:ap-south-1::standards/aws-foundational-security-best-practices/v/1.0.0
# Expected: "StandardsStatus": "PENDING", then READY after a few minutes

# Turn on the new Security Hub with the FREE core plan
aws securityhub enable-security-hub-v2 --region ap-south-1 --security-hub-plan SECURITYHUB
# Expected: {"HubV2Arn": "arn:aws:securityhub:ap-south-1:<YOUR_ACCOUNT_ID>:hubv2/..."}
# ⚠️ Leave out --security-hub-plan and you get the PAID Essentials plan.
# "Unknown options"? Your CLI is too old. Update it (2.44.6 works). Don't just remove the option.

# Open CRITICAL findings
aws securityhub get-findings --region ap-south-1 --filters \
  '{"SeverityLabel":[{"Value":"CRITICAL","Comparison":"EQUALS"}],"WorkflowStatus":[{"Value":"NEW","Comparison":"EQUALS"}],"RecordState":[{"Value":"ACTIVE","Comparison":"EQUALS"}]}' \
  --query 'Findings[].[Title,Resources[0].Id]' --output table
# Expected: one row per finding

# Tell the team someone owns a finding
aws securityhub batch-update-findings --region ap-south-1 \
  --finding-identifiers Id=<FINDING_ID>,ProductArn=<PRODUCT_ARN> \
  --workflow Status=NOTIFIED --note Text="On-call is on it",UpdatedBy=oncall
# Expected: the finding listed under ProcessedFindings

# Find your Detective graph
aws detective list-graphs --region ap-south-1 --query 'GraphList[0].Arn' --output text
# Expected: arn:aws:detective:ap-south-1:<YOUR_ACCOUNT_ID>:graph:<GRAPH_ID>   (None = Detective is off)

# Investigate one role
aws detective start-investigation --region ap-south-1 --graph-arn <GRAPH_ARN> \
  --entity-arn arn:aws:iam::<YOUR_ACCOUNT_ID>:role/shopfast-image-resizer-role \
  --scope-start-time 2026-12-17T20:00:00Z --scope-end-time 2026-12-18T20:30:00Z
# Expected: {"InvestigationId": "..."}

# Read the result
aws detective get-investigation --region ap-south-1 --graph-arn <GRAPH_ARN> --investigation-id <ID> \
  --query '[Status,Severity]' --output text
# Expected: RUNNING first, then for example: SUCCESSFUL  CRITICAL
```

Helpers in [code/cli/](code/cli/). The first three need no AWS account:

| Script | What it does |
|---|---|
| [triage.py](code/cli/triage.py) | Groups findings by resource and says what to handle first |
| [detective_report.py](code/cli/detective_report.py) | Turns an investigation into a plain-English summary |
| [cost_estimate.py](code/cli/cost_estimate.py) | Compares CSPM, Essentials and Detective monthly cost |
| [securityhub-lab.sh](code/cli/securityhub-lab.sh), [detective-lab.sh](code/cli/detective-lab.sh), [cleanup.sh](code/cli/cleanup.sh) | The labs |

### 6c. Terraform 🔴

[code/terraform/](code/terraform/README.md) builds ShopFast's findings hub: CSPM with FSBP, two automation rules, an insight, an "Investigate" button, and alerts through EventBridge and SNS. Detective and Essentials are **off by default** because they cost money.

```hcl
# HIGH on a business-critical app becomes CRITICAL
resource "aws_securityhub_automation_rule" "raise_critical_apps" {
  rule_name   = "shopfast-prod-raise-critical-apps"
  description = "HIGH findings on payments or orders-api are treated as CRITICAL"
  rule_order  = 1
  # criteria: SeverityLabel = HIGH, RecordState = ACTIVE, tag App = payments or orders-api
  # action:   Severity = CRITICAL, Criticality = 90, plus a note
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- The **security account** is the delegated administrator for GuardDuty, Security Hub and Detective.
- On-call engineers get read access plus permission to update findings. Only the pipeline can change standards and rules.
- An **SCP** (organization-wide permission limit) denies `securityhub:DisableSecurityHub` and `detective:DeleteGraph` to everyone else. Attackers like to turn alarms off.
- **First response** when a role's credentials leak: revoke the role's sessions, isolate the instance, keep it for evidence. Then investigate.

### 📈 Scalability & HA
- Both services are fully managed by AWS. There are no servers to size or patch.
- New accounts join automatically through AWS Organizations.
- One Detective graph takes up to **1,200 member accounts**. Ingestion stops above **15 TB per day**.
- Findings from Singapore are copied to the Mumbai home Region, but Singapore's Detective graph is opened in Singapore.

### 👀 Monitoring & alerts
- Page a human only for `CRITICAL` + `NEW` + `ACTIVE`. Everything else goes to a daily review.
- EventBridge gets an event for **every update** of a finding. Set the status to `NOTIFIED` when someone owns it, or the same finding pages you again.
- Set GuardDuty's finding update frequency to **15 minutes**. The default is 6 hours, so Detective sees repeats late. The change costs nothing.
- Track two numbers each week: the security score, and the age of the oldest open CRITICAL finding.

### 💰 Cost

Prices for **ap-south-1 (Mumbai)**, from the public AWS price list, **checked 22 Dec 2026**. Please check again before you rely on them.

| Item | Price | Trial |
|---|---|---|
| Security Hub core plan | No extra charge | n/a |
| CSPM security checks | $0.001 (first 100,000 a month), $0.0008 (next 400,000), then $0.0005 | 30 days |
| CSPM findings from other services | First 10,000 a month free, then $0.00003 each | 30 days |
| AWS Config recording, needed by CSPM | $0.003 per item | none |
| Essentials: EC2 instance | $0.0056944 per hour, about **$4.16 a month** | 30 days |
| Essentials: container image / Lambda function | About $0.23 / $0.35 a month | 30 days |
| Detective | **$2.50 per GB** (first 1,000 GB a month), $1.25 (next 4,000), $0.63 (next 5,000), then $0.31 | 30 days |

ShopFast's prod account, as an example:

```bash
python3 cost_estimate.py --checks 250000 --findings 60000 --ec2 380 --images 220 --lambdas 60 --identities 500 --detective-gb 900
# A. CSPM only, pay per check        $221.50   (AWS Config extra)
# B. Essentials plan, per resource $1,667.85   (includes the CSPM checks and Inspector EC2 scanning)
# Detective                        $2,250.00
```

- **Detective is the big one**, because it charges for log volume. Run it in prod only, and check the **Usage** page during the trial for your real cost.
- Turn on only the standards you need. A control shared by two standards is charged once per resource.
- **Compare A and B fairly:** if you already pay for Inspector on EC2, Essentials replaces that charge.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Enabling CSPM without AWS Config | Controls have nothing to check, and `Config.1` fails | Turn on Config recording first |
| Running `enable-security-hub-v2` without a plan | You start the **paid** Essentials plan | Add `--security-hub-plan SECURITYHUB` |
| Turning on Detective **after** an incident | No history: it can't see the past | Turn it on in prod before you need it. Baselines need about 2 weeks |
| Forgetting Detective after the trial | A bill for every GB, every day | Calendar reminder on day 25, budget alert, delete the graph in labs |
| Turning on every standard on day one | Thousands of findings, and nobody reads them | FSBP first, fix CRITICAL and HIGH, then add more |
| Sorting only by severity | A HIGH on a private server hides a real attack | Group by resource: threat + weakness comes first |
| Setting `SUPPRESSED` to "clean up" | Real problems disappear from view | Suppress only accepted risks, with a note |
| Fixing a problem but expecting the finding to vanish at once | It stays until the next check | Wait for the re-check, or look at `UpdatedAt` |
| Deleting the hacked instance first | The evidence is gone | Isolate it, take a snapshot, then investigate |

---

## 9. 🧪 Practice lab

Full steps are in [labs.md](labs.md), with answers in [solutions.md](solutions.md).

1. 🟢 **Easy: triage eight findings.** Import harmless sample findings and find the one server that matters.
2. 🟡 **Medium: automate the boring part.** Rules raise and suppress findings, and a button emails on-call.
3. 🔴 **Real-world: investigate the role.** Read a Detective investigation and write the incident summary.

🧹 One script cleans up all three: `code/cli/cleanup.sh`.

---

## 10. 🎤 Interview & certification questions

1. **A company uses GuardDuty, Inspector and Config in 30 accounts. Security wants one view. What do you use?** Security Hub with a delegated administrator account and cross-Region aggregation to a home Region.
2. **GuardDuty reports that a role's credentials were used from an unknown IP. How do you find the root cause and other affected resources with the least effort?** Amazon Detective. Open the finding in Detective, check the finding group, and run an investigation on the role.
3. **CSPM is on, but most controls show no data. Why?** AWS Config isn't recording, or isn't recording the resource types those controls need.
4. **How do you send every CRITICAL finding to on-call automatically?** An EventBridge rule on `Security Hub Findings - Imported`, filtered on severity `CRITICAL` and workflow status `NEW`, with SNS as the target.
5. **GuardDuty, Security Hub and Detective: one line each?** GuardDuty **detects** threats. Security Hub **collects and prioritizes** findings. Detective **investigates** what happened.

---

## 11. 📝 Cheat sheet

- **Security Hub** = what to fix first. **Detective** = what really happened. **GuardDuty** = detects.
- CSPM needs **AWS Config**. Detective doesn't need your own flow logs or a trail.
- Findings are kept 90 days (active) or 30 days (archived). Detective keeps up to 1 year.
- 💰 $0.001 per check, $2.50 per GB for Detective, Essentials about $4.16 per EC2 a month.
- Full sheet: [cheatsheet.md](cheatsheet.md).

**Next topic:** **Amazon Macie**. ShopFast now knows a role touched the invoices bucket. Macie answers the next question: *does that bucket hold customers' personal data?* Its findings land on the same Security Hub board.
