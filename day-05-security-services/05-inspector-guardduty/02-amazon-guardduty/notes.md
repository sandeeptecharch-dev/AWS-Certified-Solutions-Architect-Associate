# 11.5.2 Amazon GuardDuty: the night watchman

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [Topic README](../README.md); [CloudTrail](../../02-governance-ssm-cloudtrail-config/02-cloudtrail/notes.md); [VPC Flow Logs](../../../02-vpc-networking/07-sg-nacl-flow-logs/03-vpc-flow-logs/notes.md); security groups |
| **Estimated cost** | 💰 Mumbai, checked 22 Dec 2026: **$4.40 per million** CloudTrail management events, **$1.10/GB** of flow and DNS logs (first 500 GB), protection plans extra. First **30 days free** per account and Region |
| **Learning outcomes** | Name the three log sources; read a finding; pick protection plans; alert on what matters; contain a hacked instance and its stolen credentials |

> ⚠️ Code in this folder was checked offline only. It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> **3:07 AM.** `order-export-1` looks up a Bitcoin mining domain. **3:12 AM.** GuardDuty raises a High finding and the responder isolates the server.
> **3:14 AM.** A second finding: the server's IAM role credentials are being used from **outside AWS**. Isolating the server did not take those keys back.
> **3:21 AM.** The on-call engineer revokes the role's sessions. Now the attack is over.

Two things were taken: a **server** and a **key**. You have to contain both.

---

## 2. 🧠 Simple analogy

| Housing society | Amazon GuardDuty |
|---|---|
| The watchman reads the **gate register** | **CloudTrail** events: who did what in your account |
| He watches **CCTV** of who walks where | **VPC Flow Logs**: which IP talks to which IP |
| He hears the **intercom**: "connect me to a known thief" | **DNS query logs**: which names your servers look up |
| He has a **photo list of known criminals** | **Threat intelligence**: bad IP addresses and domains |
| "Flat 302 never goes out at 3 AM. Strange." | **Machine learning** on normal behaviour |
| Extra guards for the pool, the lift, the vault | **Protection plans**: S3, EKS, RDS, Lambda, malware, runtime, AI |
| He **calls you**. He does not fight the thief | GuardDuty **detects**. You (or your automation) respond |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Amazon GuardDuty:** a managed threat detection service. One click, no agent, no servers.
- **Detector:** the switch that represents GuardDuty in one account and one Region. One per Region.
- **Foundational data sources** (always on): **CloudTrail management events**, **VPC Flow Logs**, **Route 53 Resolver DNS query logs**.
- 💡 You do **not** need to turn those logs on. GuardDuty reads its own copy. It also does not give you that copy: keep your own trail for investigations.
- **Finding:** one detected problem, kept for **90 days**. If it happens again, the count goes up instead of a new finding.

| Severity | Value | Meaning | ShopFast's reaction |
|---|---|---|---|
| **Critical** | 9.0–10.0 | Several signals form one attack | Incident now |
| **High** | 7.0–8.9 | A resource is compromised | Page on-call, contain |
| **Medium** | 4.0–6.9 | Suspicious, not normal | Check the same day |
| **Low** | 1.0–3.9 | An attempt that did not succeed | Weekly review |

### 🟡 Intermediate

**How to read a finding type**

```
 CryptoCurrency : EC2 / BitcoinTool.B ! DNS
      │            │         │           └─ evidence: seen in a DNS lookup
      │            │         └───────────── what was detected
      │            └─────────────────────── which resource is affected
      └──────────────────────────────────── purpose of the attack
```

| Finding type | Plain English |
|---|---|
| `CryptoCurrency:EC2/BitcoinTool.B!DNS` | Your server looks for a mining pool |
| `UnauthorizedAccess:IAMUser/InstanceCredentialExfiltration.OutsideAWS` | A server's role credentials are used outside AWS |
| `UnauthorizedAccess:EC2/SSHBruteForce` | Someone is guessing SSH passwords (Low if you are the target, High if your server does it) |
| `Backdoor:EC2/C&CActivity.B!DNS` | Your server calls a "command and control" server |
| `Stealth:IAMUser/CloudTrailLoggingDisabled` | Someone switched off a trail |
| `AttackSequence:IAM/CompromisedCredentials` | Critical: several steps with the same stolen identity |

**Protection plans** (optional, billed separately, 30-day trial each)

| Plan | Watches | Mumbai price |
|---|---|---|
| **S3 Protection** | Object reads, writes, deletes | $1.00 per million events (first 500 M) |
| **EKS Protection** | Kubernetes audit logs | $2.21 per million (first 100 M) |
| **Runtime Monitoring** | Processes and files inside EC2, ECS on Fargate, EKS (uses an agent) | $1.81 per vCPU-month (first 500) |
| **Malware Protection for EC2** | Scans EBS disks after a suspicious finding | $0.04/GB |
| **Malware Protection for S3** | Scans new uploads | $0.1125/GB + $0.271 per 1,000 objects |
| **RDS Protection** | Login behaviour (Aurora, RDS) | $1.19 per vCPU-month |
| **Lambda Protection** | Network activity of functions | $1.10/GB (first 500 GB) |
| **AI Protection** (2026) | Amazon Bedrock and SageMaker activity | $1.10/GB (first 500 GB) |

### 🔴 Advanced

- **Extended Threat Detection:** joins weak signals over time into one **Critical** `AttackSequence` finding. On automatically, no extra charge. Since December 2025 it covers EC2 and ECS too; the more plans you enable, the more it sees.
- **DNS blind spot:** GuardDuty sees DNS only if instances use the **VPC resolver**. With 8.8.8.8 or your own DNS server, that source is empty.
- **Stolen credentials:** role credentials are temporary but stay valid for hours. Cutting the network does not cancel them (section 6b).
- **Suppression rules** archive expected findings, such as your own vulnerability scanner. Archived findings are **not** sent to EventBridge or S3, so keep the filters narrow.
- **Repeat findings** go to EventBridge every **6 hours** by default. ShopFast sets **15 minutes**. New findings are always near real time.
- **Custom detection rules** (newer feature): ready-made extra rules you can switch on, for example "VPC Flow Logs deleted".
- **Organizations:** the delegated administrator turns GuardDuty on everywhere. Members cannot switch it off.
- **Global services:** IAM events are processed in **every** Region where GuardDuty is on. Turn it on in all Regions, also the ones you do not use: that is where attackers like to start miners.

---

## 4. 🗺️ Architecture diagram

```mermaid
flowchart LR
  CT["CloudTrail events"] --> GD
  FL["VPC Flow Logs"] --> GD
  DNS["DNS query logs"] --> GD
  PP["Protection plans<br/>S3, RDS, EKS, runtime…"] --> GD
  GD["GuardDuty<br/>ML + threat lists"] --> F["Finding<br/>severity 1 to 10"]
  F -->|"≥ 7"| EB["EventBridge rule"]
  F -->|"all, encrypted"| S3[("S3 export<br/>1 year")]
  F --> SH["Security Hub"]
  EB --> SNS["SNS → on-call"]
  EB --> L["Lambda responder"]
  L -->|"1 tag · 2 quarantine SG · 3 snapshot"| EC2["order-export-1"]
```

---

## 5. ⚖️ When to use / when NOT to use

| Need | Use | Not this |
|---|---|---|
| "Tell me when something bad happens in my account" | **GuardDuty** | Reading flow logs by hand |
| Known holes in software | **Inspector** | GuardDuty |
| **Block** traffic to bad domains | **Network Firewall**, Route 53 Resolver **DNS Firewall** | GuardDuty (it only detects) |
| Block web attacks | **WAF** | GuardDuty |
| Find personal data in S3 | **Macie** | GuardDuty S3 Protection |
| Investigate a finding step by step | **Detective** | GuardDuty alone |
| Your own application logs and your own rules | A SIEM such as **OpenSearch** or a partner product | GuardDuty (it reads only its own sources) |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **GuardDuty → Get started → Enable GuardDuty.** Note which protection plans are on by default.
2. **Settings → Sample findings → Generate sample findings.** Open one and read: resource, action, actor, severity.
3. **Settings → Findings export options:** 15 minutes, S3 bucket + KMS key.
4. **Usage** page: the estimated daily cost per source, already during the trial. 💰 Look at it on day 7.

### 6b. AWS CLI 🟡

```bash
# Is GuardDuty on in this Region? (one detector per Region)
aws guardduty list-detectors --region ap-south-1
# Expected: {"DetectorIds": ["12abc34d567e8fa901bc2d34e56789f0"]}  (empty list = off)

# Which protection plans are on? Each one is billed after its trial.
aws guardduty get-detector --region ap-south-1 --detector-id <DETECTOR_ID> \
  --query "Features[?Status=='ENABLED'].Name"
# Expected: ["CLOUD_TRAIL", "DNS_LOGS", "FLOW_LOGS", "S3_DATA_EVENTS"]

# Create a fake finding to test your alerts (free, no attack happens)
aws guardduty create-sample-findings --region ap-south-1 --detector-id <DETECTOR_ID> \
  --finding-types 'CryptoCurrency:EC2/BitcoinTool.B!DNS'
# Expected: no output

# IDs of the High and Critical findings
aws guardduty list-findings --region ap-south-1 --detector-id <DETECTOR_ID> \
  --finding-criteria '{"Criterion":{"severity":{"Gte":7},"service.archived":{"Eq":["false"]}}}'
# Expected: {"FindingIds": ["0123456789abcdef0123456789abcdef", ...]}

# What does it cost so far, per source?
aws guardduty get-usage-statistics --region ap-south-1 --detector-id <DETECTOR_ID> \
  --usage-statistic-type SUM_BY_FEATURES --usage-criteria '{"Features":["CLOUD_TRAIL","FLOW_LOGS","DNS_LOGS","S3_DATA_EVENTS"]}'
# Expected: UsageStatistics.SumByFeature with an Amount in USD per feature
```

**Contain a stolen role** (the step people forget):

```bash
# Every session of this role that started before now is denied. New sessions still work.
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
aws iam put-role-policy --role-name shopfast-order-export --policy-name AWSRevokeOlderSessions \
  --policy-document "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Deny\",\"Action\":\"*\",\"Resource\":\"*\",\"Condition\":{\"DateLessThan\":{\"aws:TokenIssueTime\":\"$NOW\"}}}]}"
# Expected: no output. Healthy servers with this role recover when they get new credentials;
# until then their calls are denied, so tell the owning team.
```

Practice without AWS:

```bash
cd code/cli
python3 guardduty_triage.py list --file sample-guardduty-findings.json
python3 guardduty_triage.py correlate --file sample-guardduty-findings.json \
  --inspector ../../../01-amazon-inspector/code/cli/sample-inspector-findings.json
# Expected:
# i-0abc123def4567890 (order-export-1)
#   someone inside : CryptoCurrency:EC2/BitcoinTool.B!DNS (severity 8.0)
#   open door      : CVE-2021-44228 - ... (CRITICAL, exploit known, open since 2026-12-01)
#   do             : contain first, then rebuild from a patched image
```

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) creates the detector, the plans you choose, an encrypted S3 export, alerts for severity ≥ 7, and the **responder**. The responder has three safety locks: dry-run by default, only listed VPCs, only instances tagged `AutoIsolate=true`.

```hcl
resource "aws_cloudwatch_event_rule" "high" {
  name = "${var.project}-guardduty-high"
  event_pattern = jsonencode({
    source        = ["aws.guardduty"]
    "detail-type" = ["GuardDuty Finding"]
    detail        = { severity = [{ numeric = [">=", var.alert_min_severity] }] }
  })
}
```

The Python code is short and worth reading: [lambda/responder.py](code/terraform/lambda/responder.py).

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- On in **every account and every Region**, run from the security account.
- An SCP (Service Control Policy, an organization-wide limit) denies `guardduty:DeleteDetector`, `UpdateDetector` and `StopMonitoringMembers` to everyone but the security team.
- **Containment order:** tag → quarantine security group → snapshot → revoke role sessions → investigate → rebuild. **Never terminate first:** the disk and memory are evidence.
- Servers use **IMDSv2** and small roles, so a stolen credential opens fewer doors.

### 📈 Scalability & HA
- GuardDuty reads copies of the logs. It adds no load and no delay, and if it stopped, checkout would not notice.
- `order-export` runs in an **Auto Scaling group**: when one server is quarantined, take it out of the group and a clean one starts.
- Auto-isolation is **not** allowed on databases and single servers. There, a human decides.

### 👀 Monitoring & alerts
- ≥ 7 → page on-call. 4 to 6.9 → ticket. Below 4 → weekly review.
- Test the alarm path **every month** with a sample finding. An alarm nobody tested is a guess.
- Team numbers: time from finding to containment, and findings without an owner.

### 💰 Cost
Illustrative month, calculated with `guardduty_triage.py cost`:

| Source | Volume | Cost |
|---|---|---|
| CloudTrail management events | 140 million | $616 |
| VPC Flow + DNS logs | 900 GB | $770 |
| S3 Protection | 600 million events | $550 |
| RDS Protection | 32 vCPU | $38 |
| **Total** | | **$1,974** |

- **The surprise:** a cache setting on CloudFront was wrong, and every product image was read from S3 again. S3 events went from 600 million to **9 billion**, and S3 Protection from $550 to **$3,750**. The fix was the cache, not turning GuardDuty off.
- Runtime Monitoring removes the flow log charge for instances where the agent runs.
- Before a trial ends, look at **Usage** and decide plan by plan.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Turning it on, no alert | Findings sit in a console nobody opens | EventBridge → SNS for ≥ 7 |
| Thinking GuardDuty blocks attacks | The miner runs until someone acts | Responder, DNS Firewall, Network Firewall |
| Isolating the server only | Stolen role credentials still work | Revoke the role's sessions too |
| Terminating the hacked instance | No evidence, you never learn how they got in | Quarantine + snapshot |
| Trusting the quarantine group alone | Security groups do not filter the VPC DNS resolver, and tracked open connections may continue for a while | Stop the instance after the snapshot, use DNS Firewall |
| Custom DNS servers (8.8.8.8) | No DNS findings | Use the VPC resolver |
| On in one Region only | Miners start in a Region you never open | All Regions, or deny unused ones by SCP |
| **Disabling** instead of **suspending** | All findings and settings are deleted | Suspend, or export to S3 first |
| Forgetting Malware Protection for S3 | It is separate and keeps billing after GuardDuty is off | Delete its protection plans too |

---

## 9. 🧪 Practice lab

- [Lab 2 (Medium)](../labs.md#-lab-2-medium-make-the-watchman-call-you-guardduty): turn GuardDuty on, create sample findings, receive only the serious ones by email.
- [Lab 3 (Real-world)](../labs.md#-lab-3-real-world-contain-a-hacked-server-both): trigger one real finding safely, contain the server, and connect it to the open door.

---

## 10. 🎤 Interview & certification questions

1. **Detect crypto mining and stolen credentials with the least effort. Which service?** GuardDuty. No agents, no log setup.
2. **Do you have to enable VPC Flow Logs for GuardDuty?** No. It uses its own independent copy. Turn them on only if *you* want to read them.
3. **GuardDuty reports `InstanceCredentialExfiltration.OutsideAWS`. What do you do?** Revoke the role's older sessions, isolate the instance, check CloudTrail for what the credentials did, rebuild from a clean image, fix the entry hole.
4. **Isolate compromised instances automatically. How?** GuardDuty → EventBridge rule on severity → Lambda (or Step Functions) → quarantine security group + snapshot.
5. **All 60 accounts must have GuardDuty, and members must not switch it off.** AWS Organizations with a delegated administrator and auto-enable for all accounts.

---

## 11. 📝 Cheat sheet

- Reads CloudTrail events, flow logs and DNS logs on its own. Detects, does not block.
- Severity: Low < 4, Medium < 7, High < 9, Critical 9+. Findings live 90 days: export to S3.
- Protection plans are separate switches with separate bills.
- Contain: tag → quarantine SG → snapshot → revoke sessions → rebuild.
- 30 days free. Mumbai: $4.40/M events, $1.10/GB logs.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next:** the [practice labs](../labs.md) put both services on one story.
