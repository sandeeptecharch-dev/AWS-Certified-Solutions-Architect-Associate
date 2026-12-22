# 11.2.2 AWS CloudTrail: the gate register that records who did what, when and from where

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [Topic README](../README.md); IAM users vs roles; [4.1 S3](../../../04-storage-s3/01-amazon-s3/README.md) buckets and policies; [11.1.2 KMS](../../01-data-security-acm-kms-secrets/02-kms/notes.md) |
| **Estimated cost** | **Event history: free** (90 days of management events). Trails: **first copy of management events free**; extra copies $2.00 per 100,000 events; data events and network activity events $0.10 per 100,000; Insights $0.35 per 100,000 management events analysed (per insight type). CloudTrail Lake: $0.75/GB ingestion (1-year extendable) or $2.50/GB (7-year), queries $0.005/GB scanned. Plus S3 and KMS. Lab: **cents** |
| **Learning outcomes** | Read a CloudTrail event, build a secure multi-Region (and organization) trail, choose management vs data vs Insights events, prove logs were not edited, alert on dangerous API calls in seconds, and run a real "who did it?" investigation |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, `who_did_it.py` on sample records). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> Saturday, 2:13 AM. ShopFast's payments security group suddenly allowed **port 22 from 0.0.0.0/0**.
> Monday's question from the CISO: **"Who did it, from where, and what else did they touch?"**
> One team answered in **10 minutes**, with proof. CloudTrail showed an IAM user `vendor-payments-dev`, console login **without MFA** from an unknown IP, the SG change, and two blocked attempts to **stop CloudTrail and AWS Config**. Without CloudTrail, the answer would have been "we don't know".

---

## 2. 🧠 Simple analogy

The society's **gate register + CCTV**.

| Gate register / CCTV | CloudTrail |
|---|---|
| Every entry: name, flat visited, time, vehicle number | Every **API call**: identity, action, time, source IP, user agent, request, result |
| The guard's **register for the last 3 months** stays at the gate | **Event history**: last **90 days** of management events, free, always on |
| Copies of the register sent to the **head office strong room** | A **trail** delivering log files to an S3 bucket (kept for years) |
| "Who **opened** which flat's door" (not only who entered the gate) | **Data events**: S3 object reads/writes, Lambda invokes, DynamoDB items |
| A guard who notices "30 visitors to one flat tonight, usually 2" | **CloudTrail Insights**: unusual API call or error rates |
| Pages stamped and signed so nobody can tear one out unnoticed | **Log file integrity validation**: signed hourly digest files |
| The CCTV room is locked; switching off cameras raises an alarm | Org trail + SCP deny `StopLogging` + alarm on trail changes |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **CloudTrail records API calls** made in your AWS account: from the console, CLI, SDKs, and AWS services acting for you. Every click in the console is an API call underneath.
- It answers: **who** (`userIdentity`), **what** (`eventSource` + `eventName`), **when** (`eventTime`, UTC), **where from** (`sourceIPAddress`, `userAgent`), **on what** (`requestParameters`, `resources`), and **did it work** (`errorCode`).
- **Three kinds of events:**

| Kind | Example | On by default? | Price on a trail |
|---|---|---|---|
| **Management events** (control plane) | `RunInstances`, `CreateUser`, `AuthorizeSecurityGroupIngress`, `ConsoleLogin` | ✅ (event history) | First copy **free**, extra copies $2/100k |
| **Data events** (data plane, high volume) | S3 `GetObject`/`PutObject`, Lambda `Invoke`, DynamoDB `PutItem`, Secrets Manager… | ❌ | $0.10/100k |
| **Network activity events** | API calls through a **VPC endpoint** (allowed or denied by the endpoint policy) | ❌ | $0.10/100k |

- **Event history:** console → CloudTrail → Event history. 90 days, management events only, **per Region**, free, searchable by user, event name, resource, etc.
- **Trail:** a configuration that **delivers events to S3** (and optionally CloudWatch Logs and EventBridge) so you keep them beyond 90 days. Files arrive about every 5 minutes (usually within ~5 minutes of the call, up to ~15).
- A sample event (trimmed):

```json
{
  "eventTime": "2026-12-19T20:43:52Z",
  "eventSource": "ec2.amazonaws.com",
  "eventName": "AuthorizeSecurityGroupIngress",
  "awsRegion": "ap-south-1",
  "sourceIPAddress": "103.21.58.77",
  "userIdentity": { "type": "IAMUser", "userName": "vendor-payments-dev" },
  "requestParameters": { "groupId": "sg-0payments0123456",
    "ipPermissions": { "items": [ { "fromPort": 22, "ipRanges": { "items": [ { "cidrIp": "0.0.0.0/0" } ] } } ] } }
}
```

### 🟡 Intermediate

- **Multi-Region trail** (the default in the console, and the only sane choice): one trail records **all Regions**, including ones you never use. Attackers love idle Regions for crypto-mining.
- **Global service events** (IAM, STS, CloudFront, Route 53) are logged in **us-east-1**. A multi-Region trail includes them once.
- **Organization trail:** created in the management account (or a **delegated administrator**). Logs **every account** in AWS Organizations to one central bucket. Member accounts can see it but **cannot stop or delete** it.
- **Log file layout in S3:** `AWSLogs/<account-id>/CloudTrail/<region>/YYYY/MM/DD/<account>_CloudTrail_<region>_<time>_<random>.json.gz`.
- **Encryption:** SSE-S3 by default; production uses **SSE-KMS** with a customer managed key whose policy lets CloudTrail encrypt **only for that trail** (`aws:SourceArn`) and lets investigators decrypt.
- **Log file integrity validation:** CloudTrail writes a **digest file every hour** with SHA-256 hashes of the log files, signed with a private key. `aws cloudtrail validate-logs` proves nothing was changed, deleted or added. Auditors (PCI DSS, SOC 2, RBI) ask for this.
- **CloudWatch Logs integration:** the trail also streams events to a log group. **Metric filters** turn patterns ("root login", "StopLogging") into metrics and **alarms**.
- **EventBridge integration:** every management event a trail records is also an EventBridge event `AWS API Call via CloudTrail`. Rules react in **seconds**: SNS, Lambda, SSM Automation. ⚠️ API-call events need **at least one trail** that is logging; event history alone is not enough.
- **Event selectors:** basic (management on/off, read/write, S3/Lambda data events) or **advanced event selectors** (filter on `eventCategory`, `resources.type`, `resources.ARN`, `eventName`, `readOnly`, …). Advanced selectors keep data-event cost down: "**writes only** on the invoices bucket".

### 🔴 Advanced

- **CloudTrail Insights:** learns the normal rate of write API calls and error rates, then flags anomalies ("`RunInstances` 40× normal at 3 AM", "`AccessDenied` spike"). Works on management events and (since late 2025) data events. 💰 per event analysed.
- **CloudTrail Lake:** a managed, SQL-queryable **event data store** (no S3 + Athena setup). Can also ingest **AWS Config configuration items**, Audit Manager evidence and non-AWS events. Two pricing options: **1-year extendable** ($0.75/GB, extend up to 10 years at $0.023/GB-month) or **7-year** ($2.50/GB for the first 5 TB/month). Queries $0.005/GB scanned. Good for investigations; expensive for "log everything forever".
- **Data event aggregation (Nov 2025):** summarizes high-volume data events into 5-minute aggregates for security monitoring, $0.03 per 100,000 events analysed, cheaper than raw data events everywhere.
- **Athena on the S3 bucket:** the classic, cheapest way to query years of logs. Partition projection on account/Region/date keeps scans small.
- **Protecting the trail itself:**
  - **SCP** (Service Control Policy) in AWS Organizations: deny `cloudtrail:StopLogging`, `DeleteTrail`, `UpdateTrail`, `PutEventSelectors` except for a break-glass role.
  - Bucket in a separate **log archive account**; **S3 Object Lock** (WORM: write once, read many) for retention; bucket policy denies deletes.
  - Alarm on `StopLogging`/`DeleteTrail` via EventBridge (seconds) and metric filter (minutes).
- **Reading identities right:**
  - `AssumedRole` → look at `sessionContext.sessionIssuer.userName` (the role) and the session name (often the human's SSO email).
  - `invokedBy: ecs-tasks.amazonaws.com` or `sourceIPAddress: config.amazonaws.com` → an AWS service acted for you.
  - Follow an attacker across services with `userIdentity.accessKeyId` or the session's `principalId`.
- **Limits:** 5 trails per Region per account; event history `LookupEvents` is throttled at **2 requests per second** per account per Region; max 50 results per page. For real investigations, query the S3 logs (Athena) or CloudTrail Lake.
- **2026 additions:** EventBridge data plane logging to CloudTrail (May 2026), AWS Organizations emits CloudTrail events for account membership changes (May 2026). New services add events all the time: check `eventSource` lists before writing filters.

---

## 4. 🗺️ Architecture diagram

### 4a. ShopFast's organization trail

```mermaid
flowchart LR
  subgraph ORG["AWS Organization (SCP: deny StopLogging/DeleteTrail)"]
    P["shopfast-prod<br/>account"]
    S["shopfast-staging<br/>account"]
    D["shopfast-dev<br/>account"]
  end
  P & S & D -->|"all Regions, management events<br/>+ S3 invoice writes (data events)"| T["Organization trail<br/>shopfast-audit"]
  T -->|"SSE-KMS, every ~5 min"| B[("Log archive account<br/>S3 bucket<br/>versioned + Object Lock<br/>Glacier IR after 90 days")]
  T -->|"hourly signed digest"| B
  T --> CWL["CloudWatch Logs<br/>metric filters → alarms"]
  T --> EB["EventBridge<br/>'AWS API Call via CloudTrail'"]
  EB -->|"StopLogging, root login"| SNS["SNS → security on-call"]
  CWL --> SNS
  B --> ATH["Athena / CloudTrail Lake<br/>investigations"]
```

### 4b. The 10-minute investigation

```
 Alert: "SecurityGroupChanges >= 1"  (CloudWatch alarm, 20:48 IST)
   │
   ├─ 1. Event history → EventName = AuthorizeSecurityGroupIngress
   │       who:  user/vendor-payments-dev   from: 103.21.58.77   when: 20:43:52Z
   │
   ├─ 2. Event history → User name = vendor-payments-dev   (what ELSE did they do?)
   │       ConsoleLogin (MFAUsed: No) · StopConfigurationRecorder (AccessDenied, SCP)
   │       StopLogging (AccessDenied, SCP) · CreateAccessKey (us-east-1, IAM is global)
   │
   ├─ 3. Contain: deactivate keys, attach deny-all policy, revoke sessions
   │
   └─ 4. Prove: validate-logs on the window → "All log files are valid"
```

---

## 5. ⚖️ When to use / when NOT to use

| Question you are asking | Use | Not this |
|---|---|---|
| "**Who** changed the security group?" | **CloudTrail** | AWS Config (it shows *what* changed, then links to CloudTrail for *who*) |
| "What did this SG look like last Tuesday? Is it compliant?" | **AWS Config** ([11.2.3](../03-aws-config/notes.md)) | CloudTrail (you'd have to replay every event) |
| "Which IPs talked to the DB on port 5432?" | **VPC Flow Logs** ([2.7](../../../02-vpc-networking/07-sg-nacl-flow-logs/03-vpc-flow-logs/notes.md)) | CloudTrail (no packet-level data) |
| "Why is the app slow / erroring?" | **CloudWatch** logs/metrics, **X-Ray** | CloudTrail (API audit, not app logs) |
| "Is someone attacking us right now?" | **GuardDuty** (reads CloudTrail, Flow Logs, DNS for you) | Hand-written CloudTrail filters only |
| Keep audit logs 7 years, cheapest | Trail → S3 → Glacier IR, query with Athena | CloudTrail Lake 7-year for everything |
| Fast SQL investigations, no setup | **CloudTrail Lake** (1-year extendable) | Event history (90 days, 2 TPS, simple filters) |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **CloudTrail → Event history:** filter **Event name = `ConsoleLogin`**. Open one event and read `userIdentity`, `sourceIPAddress`, `additionalEventData.MFAUsed`.
2. **CloudTrail → Trails → Create trail:** name `shopfast-lab112-trail`, new S3 bucket, **Log file validation: enabled**, SSE-KMS optional (💰 $1/month for a new key).
3. Events: **Management events, Read + Write**. Leave data events and Insights off for the lab.
4. Optional: **CloudWatch Logs: enabled**, new log group, new IAM role.
5. **EventBridge → Rules → Create:** pattern *AWS API Call via CloudTrail*, service CloudTrail, event names `StopLogging`, `DeleteTrail` → SNS topic.

### 6b. AWS CLI 🟡

```bash
# Who opened a security group in the last 90 days? (Event history, free)
aws cloudtrail lookup-events --region ap-south-1 \
  --lookup-attributes AttributeKey=EventName,AttributeValue=AuthorizeSecurityGroupIngress \
  --max-results 5 --query 'Events[].[EventTime,Username,Resources[0].ResourceName]' --output table
# Expected: | 2026-12-19T20:43:52 | vendor-payments-dev | sg-0payments0123456 |

# Everything one user did (follow the trail of an incident)
aws cloudtrail lookup-events --region ap-south-1 \
  --lookup-attributes AttributeKey=Username,AttributeValue=vendor-payments-dev \
  --query 'Events[].[EventTime,EventName]' --output text
# Expected: one line per event: time + event name (IAM events appear in us-east-1: repeat with --region us-east-1)

# Create a multi-Region trail with log file validation (bucket + policy must exist)
aws cloudtrail create-trail --region ap-south-1 --name shopfast-audit \
  --s3-bucket-name shopfast-cloudtrail-<YOUR_ACCOUNT_ID>-ap-south-1 \
  --is-multi-region-trail --include-global-service-events --enable-log-file-validation \
  --kms-key-id alias/shopfast-lab-cloudtrail --query TrailARN --output text
# Expected: arn:aws:cloudtrail:ap-south-1:<YOUR_ACCOUNT_ID>:trail/shopfast-audit

# A new trail does nothing until you start it
aws cloudtrail start-logging --region ap-south-1 --name shopfast-audit
aws cloudtrail get-trail-status --region ap-south-1 --name shopfast-audit --query '[IsLogging,LatestDeliveryTime]'
# Expected: [true, "2026-12-21T09:05:13Z"] (delivery time appears after the first file)

# Log only WRITES to the invoices bucket as data events (advanced selectors)
aws cloudtrail put-event-selectors --region ap-south-1 --trail-name shopfast-audit --advanced-event-selectors '[
  {"Name":"Management","FieldSelectors":[{"Field":"eventCategory","Equals":["Management"]}]},
  {"Name":"Invoice writes","FieldSelectors":[{"Field":"eventCategory","Equals":["Data"]},
    {"Field":"resources.type","Equals":["AWS::S3::Object"]},{"Field":"readOnly","Equals":["false"]},
    {"Field":"resources.ARN","StartsWith":["arn:aws:s3:::shopfast-prod-invoices-<YOUR_ACCOUNT_ID>/"]}]}]'
# Expected: JSON echo of the selectors; 💰 $0.10 per 100,000 matching events

# Prove the logs were not edited (digests are hourly, so wait an hour after creating the trail)
aws cloudtrail validate-logs --region ap-south-1 \
  --trail-arn arn:aws:cloudtrail:ap-south-1:<YOUR_ACCOUNT_ID>:trail/shopfast-audit \
  --start-time 2026-12-21T00:00:00Z
# Expected: "Results requested for 2026-12-21T00:00:00Z to ... / Results found ... / 12/12 digest files valid / 140/140 log files valid"

# List all trails, including org trails and ones from other Regions
aws cloudtrail describe-trails --include-shadow-trails \
  --query 'trailList[].[Name,HomeRegion,IsMultiRegionTrail,IsOrganizationTrail]' --output table
# Expected: one row per trail
```

**CloudWatch Logs Insights** on the trail's log group (ShopFast's top 3 queries):

```sql
-- 1. Console logins without MFA
fields eventTime, userIdentity.userName, sourceIPAddress
| filter eventName = "ConsoleLogin" and additionalEventData.MFAUsed != "Yes"
| sort eventTime desc

-- 2. Who is getting AccessDenied the most (probing or a broken deploy?)
filter errorCode like /AccessDenied|UnauthorizedOperation/
| stats count(*) as denied by userIdentity.arn, eventName
| sort denied desc | limit 20

-- 3. Every security group change today
filter eventSource = "ec2.amazonaws.com" and eventName like /SecurityGroup/
| fields eventTime, userIdentity.arn, eventName, requestParameters.groupId
```

Lab scripts: [code/cli/cloudtrail-lab.sh](code/cli/cloudtrail-lab.sh), [code/cli/cleanup.sh](code/cli/cleanup.sh). Helper: [code/cli/who_did_it.py](code/cli/who_did_it.py) turns raw events (event history output or S3 log files) into "who did what, when, from where" with risk flags. Try it now: `python3 who_did_it.py sample-cloudtrail-records.json --risky-only`.

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) builds ShopFast's audit trail: KMS key (CloudTrail may encrypt only for this trail), versioned TLS-only bucket with lifecycle to Glacier IR, optional Object Lock and a no-delete policy outside labs, a multi-Region (optionally organization) trail with log file validation and advanced event selectors, a CloudWatch Logs copy with **6 CIS-style metric filters and alarms**, and an EventBridge rule for trail tampering.

```hcl
resource "aws_cloudtrail" "audit" {
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true
  kms_key_id                    = aws_kms_key.trail[0].arn
  advanced_event_selector {
    name = "All management events"
    field_selector {
      field  = "eventCategory"
      equals = ["Management"]
    }
  }
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- **One organization trail**, all Regions, logging to a bucket in a separate **log archive account**. Nobody in the workload accounts can read or delete it.
- SSE-KMS with a dedicated key, **log file validation**, versioning, **Object Lock** (Governance, 1 year), lifecycle to 7 years.
- SCP denies `StopLogging`, `DeleteTrail`, `UpdateTrail`, `PutEventSelectors`, and Config recorder changes for everyone except the break-glass role.
- Data events only where they matter: **writes** to the invoices bucket, `GetSecretValue` on production secrets.

### 📈 Scalability & HA
- CloudTrail is a managed, Regional service; a multi-Region trail keeps working if one Region has trouble (events are logged in the Region where they happen).
- S3 absorbs any volume. Athena with partition projection queries years of logs in seconds.
- `LookupEvents` is throttled (2 TPS): automation should read S3/CloudTrail Lake, not hammer event history.

### 👀 Monitoring & alerts
- EventBridge (seconds): `StopLogging`, `DeleteTrail`, root `ConsoleLogin`, `CreateAccessKey` for humans, `DeleteBucket`.
- Metric filters + alarms (minutes): root usage, console login without MFA, SG/NACL/route changes, burst of `AccessDenied`, Config recorder changes.
- **GuardDuty** reads CloudTrail management events for threat detection (lesson 11.4), and **Security Hub** controls `CloudTrail.1`–`CloudTrail.7` check the trail setup.
- AWS Config rules `cloudtrail-enabled`, `multi-region-cloudtrail-enabled`, `cloud-trail-log-file-validation-enabled`, `cloud-trail-encryption-enabled`.

### 💰 Cost
- Management events, first copy: **$0** for 3 accounts × all Regions.
- Data events: invoice **writes** only ≈ 30 M/month × $0.10/100k = **$30/month**. Logging GETs too would add ~2 B events = **$2,000/month**: that's why `readOnly = false`.
- S3: ~40 GB/month of compressed logs, mostly in Glacier IR → **~$3/month** growing slowly. KMS key $1/month (Bucket Key on).
- CloudWatch Logs copy: ~25 GB/month × $0.67/GB ≈ **$17/month** with 90-day retention.
- Watch out: Control Tower **and** a hand-made trail = a second paid copy ($2/100k). One ShopFast dev account paid **$380/month** for a forgotten duplicate trail.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Relying on event history only | After 90 days the evidence is gone; no data events | A trail to S3 with long retention |
| Single-Region trail | Crypto-miners in `sa-east-1` go unseen | `is_multi_region_trail = true` |
| Bucket policy without `aws:SourceArn` | Another account's trail could write into your bucket (confused deputy) | Add `aws:SourceArn` = your trail ARN |
| Trail created but `start-logging` never ran (CLI) | Nothing recorded | `get-trail-status` → `IsLogging: true` |
| KMS key policy missing CloudTrail permissions | Trail stops delivering (`InsufficientEncryptionPolicyException`) | Allow `kms:GenerateDataKey*` for `cloudtrail.amazonaws.com` with the encryption context |
| S3 data events for **all** buckets, read + write | Bill explodes | Advanced selectors: specific buckets, `readOnly = false` |
| Two trails logging the same management events | $2 per 100,000 events for the copy | One org trail; delete duplicates |
| Looking for IAM events in ap-south-1 | "Event not found" | Global services log in **us-east-1** |
| Expecting real-time logs in S3 | Files arrive every ~5 minutes | Use EventBridge for real-time reactions |
| Reading `sourceIPAddress = AWS Internal` as an attacker | Wrong conclusion | The console or an AWS service made the call; look at `userIdentity` |

---

## 9. 🧪 Practice lab

[Lab 2 (Medium)](../labs.md#-lab-2-medium-who-opened-port-22-cloudtrail) creates a multi-Region trail with log file validation, opens port 22 on the Lab 1 security group, finds the event in event history, explains it with `who_did_it.py`, and validates the log files an hour later. The open port is left for Lab 3 to catch. Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **An auditor asks you to prove CloudTrail logs weren't modified after delivery. How?** Enable **log file integrity validation**; run `aws cloudtrail validate-logs` against the hourly signed digest files. Add S3 Object Lock and a separate log archive account for stronger protection.
2. **You need every account and every Region logged, and member accounts must not be able to turn it off.** An **organization trail** from the management account (or delegated admin), multi-Region, to a central bucket; SCP denying `StopLogging`/`DeleteTrail`.
3. **Security wants to know who downloaded objects from the invoices bucket.** Management events don't show it. Enable **S3 data events** (`GetObject`) for that bucket only, with advanced event selectors to control cost.
4. **You must react within seconds when someone disables CloudTrail.** EventBridge rule on `AWS API Call via CloudTrail` with `eventName` `StopLogging`/`DeleteTrail` → SNS or Lambda (which can call `StartLogging` again). A trail must be logging for EventBridge to receive API-call events.
5. **The bill shows CloudTrail $600/month in a dev account. Likely cause?** A second trail (paid copy of management events) or broad data events (S3 reads on a busy bucket). Remove duplicates; narrow selectors.

---

## 11. 📝 Cheat sheet

- CloudTrail = **who did what, when, from where** (API audit). Config = what it looks like. Flow Logs = network packets.
- Event history: 90 days, management events, free, per Region, 2 TPS.
- Trail: S3 (+ CWL, EventBridge). Multi-Region + global events + **log file validation** + SSE-KMS.
- Management events: first copy free, extra copy $2/100k. Data & network activity events $0.10/100k. Insights $0.35/100k.
- Protect it: org trail, SCP, separate log account, Object Lock, alarms on `StopLogging`.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [11.2.3 AWS Config](../03-aws-config/notes.md): the building inspector who keeps a photo album of every flat and flags rule breakers.
