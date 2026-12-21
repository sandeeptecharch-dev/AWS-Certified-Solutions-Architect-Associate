# 11.2.3 AWS Config: the building inspector with a photo album of every flat

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [Topic README](../README.md); [11.2.1 Systems Manager](../01-systems-manager/notes.md) (Automation runbooks); [11.2.2 CloudTrail](../02-cloudtrail/notes.md) |
| **Estimated cost** | 💰 **$0.003 per configuration item** recorded (continuous) or **$0.012 per daily item**; rule evaluations **$0.001** each for the first 100,000/month, then $0.0008 (next 400,000), then $0.0005; conformance pack evaluations priced the same way; remediation = SSM Automation $0.002/step; plus S3. Advanced queries: no extra charge. Lab: **well under $0.50** |
| **Learning outcomes** | Explain configuration items, recorders and rules; turn on Config cheaply; pick managed rules; auto-remediate with SSM Automation; read a resource's history; aggregate many accounts; and keep the Config bill under control |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, `config_report.py` on sample data). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> The payments security group allowed **port 22 from 0.0.0.0/0** for **6 weeks** before a pentester found it. Nobody noticed, because nobody was looking.
> ShopFast then turned on AWS Config with the `restricted-ssh` rule and **auto-remediation**. The next time (the Saturday 2:13 AM story in [CloudTrail](../02-cloudtrail/notes.md)), the rule went **NON_COMPLIANT within ~3 minutes**, an SSM Automation runbook **removed the rule**, and the auditors got a timeline: "open at 20:43:52, closed at 20:46:52, by whom, and what it looked like before and after".

---

## 2. 🧠 Simple analogy

The society's **building inspector**.

| Building inspector | AWS Config |
|---|---|
| Takes a **photo** of a flat every time something changes (new door, new window) | A **configuration item (CI)**: a JSON snapshot of a resource after each change |
| The **photo album** per flat, in date order | **Configuration history** / timeline of each resource |
| The **society rulebook**: "no ground-floor windows without grills" | **Config rules** (managed or custom) |
| Marks each flat ✅ or ❌ against the rulebook | **Compliance**: `COMPLIANT` / `NON_COMPLIANT` / `NOT_APPLICABLE` |
| Sends the **maintenance crew** to fix a violation | **Remediation** with SSM Automation runbooks |
| A **checklist pack** for the fire audit | **Conformance pack** (many rules + remediations, deployed together) |
| The **federation office** that sees every society's report | **Aggregator** (all accounts, all Regions) |
| The inspector **doesn't stop** you building the window; the gate guard does | Config is **detective**, not preventive. SCPs, IAM and CloudFormation Hooks prevent |

> 🔑 Remember the trio: **CloudTrail = who did it**. **Config = what it looks like now, what it looked like before, and is it allowed**. **Systems Manager = go and fix it.**

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Configuration recorder:** turns Config on in a Region. It watches resources and writes a **configuration item** whenever one is created, changed or deleted. Only **one customer-managed recorder per account per Region**.
- **Configuration item (CI):** the resource's attributes (e.g. SG rules, tags, VPC), its **relationships** (this SG is attached to these ENIs/instances), a capture time and a status. 💰 You pay per CI.
- **Delivery channel:** where Config writes **history files** and daily **snapshots** (S3), and optional notifications (SNS).
- **Config rule:** a check that marks resources compliant or not.
  - **AWS managed rules:** hundreds of ready-made checks (`restricted-ssh`, `s3-bucket-public-read-prohibited`, `encrypted-volumes`, `required-tags`, `cloudtrail-enabled`…). AWS added 191 in July 2026 alone.
  - **Custom rules:** your own logic in **Lambda** or in **CloudFormation Guard** (a policy-as-code language, no Lambda needed).
- **Triggers:** **configuration change** (evaluate when an in-scope resource changes) or **periodic** (every 1, 3, 6, 12 or 24 hours, e.g. "is CloudTrail on?").
- Config is **Regional**. Turn it on in every Region you use (and the ones you don't, if you want to catch surprises).

### 🟡 Intermediate

- **What to record:**
  - **All supported types** (prod default) or **specific types** (labs, cost control) or **all except** some (`EXCLUSION_BY_RESOURCE_TYPES`).
  - **Global types** (IAM users, roles, policies) are the same in every Region: record them in **one Region only**.
  - **Recording frequency:** **continuous** (every change, $0.003) or **daily** (at most one CI per resource per 24 h if it changed, $0.012). Use **overrides**: continuous for SGs and IAM, daily for noisy types.
- **Remediation:** attach an **SSM Automation runbook** to a rule.
  - **Manual:** a human clicks "Remediate" (start here).
  - **Automatic:** runs on every NON_COMPLIANT result, with retries and rate limits.
  - Runbooks used at ShopFast: `AWS-DisableIncomingSSHOnPort22`, `AWS-DisableS3BucketPublicReadWrite`, `AWSConfigRemediation-EnableCloudTrailLogFileValidation`, `AWS-EnableS3BucketEncryption`.
  - Needs an **IAM role** that `ssm.amazonaws.com` can assume, with only the permissions the fix needs.
- **Resource timeline:** console → resource → **Resource timeline** shows each CI, the diff, **compliance changes**, and links to the **CloudTrail events** that caused them. That's how Config + CloudTrail answer "what changed and who did it" together.
- **Advanced queries:** SQL-like `SELECT` over the current configuration of every resource: "all EC2 instances of type t2.*", "all SGs with port 22 open". No extra charge.
- **EventBridge:** `Config Rules Compliance Change` and `Configuration Item Change Notification` events drive alerts and custom fixes.

### 🔴 Advanced

- **Conformance packs:** a YAML template of rules + remediations deployed as one unit (per account or across an Organization). AWS provides sample packs: **CIS AWS Foundations**, **PCI DSS**, **Operational Best Practices for NIST 800-53**, **RBI** (Reserve Bank of India) and more. Compliance score per pack.
- **Aggregators:** a read-only view of config and compliance from **many accounts and Regions** in one account (usually the security/audit account). Works with AWS Organizations, so new accounts appear automatically.
- **Organization rules and conformance packs:** deploy the same rules to every account from the management account or a **delegated administrator**. Member accounts can't delete them.
- **Proactive evaluation:** some managed rules can check a resource **before** it is created (CloudFormation Hooks call Config). That moves part of Config from detective to preventive.
- **Service-linked recorders (2025):** other AWS services (e.g. CloudWatch telemetry features) can create their own Config recorders for the types they need. They don't replace your customer-managed recorder.
- **Security Hub** uses Config rules under the hood for most of its controls. Turning on Security Hub standards **creates Config rules** (and evaluations you pay for).
- **CloudTrail Lake** can ingest Config CIs so you can join "who" and "what" in one SQL query.
- **Custom Guard rule example** (ShopFast: every bucket must have Object Lock on the audit buckets):

```
rule audit_bucket_object_lock when resourceType == "AWS::S3::Bucket" {
  supplementaryConfiguration.ObjectLockConfiguration.objectLockEnabled == "Enabled"
}
```

---

## 4. 🗺️ Architecture diagram

### 4a. Detect → alert → fix → prove

```mermaid
flowchart LR
  CHG["Someone opens port 22<br/>on sg-payments"] --> REC["Config recorder<br/>(continuous)"]
  CHG -.->|"API call"| CT["CloudTrail<br/>who / when / where"]
  REC -->|"configuration item"| HIST[("S3: history<br/>+ daily snapshots")]
  REC --> RULE{"Rule restricted-ssh"}
  RULE -->|"NON_COMPLIANT"| EB["EventBridge<br/>Compliance Change"]
  EB --> SNS["SNS → security on-call"]
  RULE -->|"auto-remediation"| AUTO["SSM Automation<br/>AWS-DisableIncomingSSHOnPort22"]
  AUTO -->|"RevokeSecurityGroupIngress"| SG["sg-payments<br/>back to COMPLIANT"]
  CT -. "linked in resource timeline" .-> HIST
  HIST --> AGG["Aggregator in<br/>security account"]
```

### 4b. ShopFast multi-account setup

```
 Management account ── delegated admin ──► Security account (ap-south-1)
                                              ├─ Config aggregator: all accounts, all Regions
                                              ├─ Organization conformance pack: CIS + "shopfast-baseline"
                                              └─ Security Hub (reads Config rule results)
 Every member account, every Region:
   recorder: continuous for SG, IAM*, S3, RDS, KMS, CloudTrail · daily for EC2::NetworkInterface
   (* IAM/global types recorded in ap-south-1 only)
   delivery channel → log archive account S3 bucket
```

---

## 5. ⚖️ When to use / when NOT to use

| Need | Use | Not this |
|---|---|---|
| "Is every SG free of 0.0.0.0/0:22, right now and continuously?" | **Config rule** | A weekly script |
| "What did this RDS instance's config look like last month?" | **Config timeline** | CloudTrail (you'd rebuild state from events) |
| "Who changed it?" | **CloudTrail** (linked from the timeline) | Config alone |
| "Make it impossible to open port 22" | **SCP / IAM / Firewall Manager** (preventive) | Config (detective; it fixes after the fact) |
| "Block a non-compliant CloudFormation stack before it deploys" | **CloudFormation Hooks / Guard**, Config proactive rules | Detective rules only |
| One dashboard of findings from Config, GuardDuty, Inspector | **Security Hub** | Config console only |
| Audit evidence collection for SOC 2 / PCI | **Audit Manager** (uses Config + CloudTrail) | Screenshots |
| Count/inventory of resources | Config advanced query or **Resource Explorer** | Spreadsheets |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **AWS Config → Get started** (1-click setup): **Specific resource types** for the lab: SecurityGroup, Instance, Volume, S3 Bucket, CloudTrail Trail. Recording: **Continuous**.
2. S3 bucket: create new. Role: **AWSServiceRoleForConfig**.
3. Rules: add **restricted-ssh** and **required-tags** (`tag1Key = Project`, `tag2Key = Environment`).
4. **Rules → restricted-ssh → Actions → Manage remediation:** Manual, action `AWS-DisableIncomingSSHOnPort22`, resource ID parameter `SecurityGroupIds`, `AutomationAssumeRole` = your remediation role.
5. Open a non-compliant SG → **Resource timeline**: see the change, the compliance flip and the CloudTrail event.

### 6b. AWS CLI 🟡

```bash
# Is Config on in this Region? Is it recording?
aws configservice describe-configuration-recorder-status --region ap-south-1 \
  --query 'ConfigurationRecordersStatus[].[name,recording,lastStatus]' --output table
# Expected: | default | True | SUCCESS |

# Add a managed rule: no SSH from the internet
aws configservice put-config-rule --region ap-south-1 --config-rule '{
  "ConfigRuleName":"shopfast-restricted-ssh",
  "Source":{"Owner":"AWS","SourceIdentifier":"INCOMING_SSH_DISABLED"},
  "Scope":{"ComplianceResourceTypes":["AWS::EC2::SecurityGroup"]}}'
# Expected: no output (success)

# Compliance summary per rule
aws configservice describe-compliance-by-config-rule --region ap-south-1 \
  --query 'ComplianceByConfigRules[].[ConfigRuleName,Compliance.ComplianceType]' --output table
# Expected: | shopfast-restricted-ssh | NON_COMPLIANT |

# Which resources break the rule?
aws configservice get-compliance-details-by-config-rule --region ap-south-1 \
  --config-rule-name shopfast-restricted-ssh --compliance-types NON_COMPLIANT \
  --query 'EvaluationResults[].EvaluationResultIdentifier.EvaluationResultQualifier.ResourceId' --output text
# Expected: sg-0payments0123456

# Fix one resource with the attached runbook (remediation must be configured on the rule)
aws configservice start-remediation-execution --region ap-south-1 --config-rule-name shopfast-restricted-ssh \
  --resource-keys resourceType=AWS::EC2::SecurityGroup,resourceId=sg-0payments0123456
# Expected: {"FailedItems": []}

# The resource's history (newest first)
aws configservice get-resource-config-history --region ap-south-1 \
  --resource-type AWS::EC2::SecurityGroup --resource-id sg-0payments0123456 --limit 5 \
  --query 'configurationItems[].[configurationItemCaptureTime,configurationItemStatus]' --output table
# Expected: rows like | 2026-12-19T20:46:58Z | OK | and | 2026-12-19T20:44:02Z | OK |

# Advanced query: every security group and its tags (no extra charge)
aws configservice select-resource-config --region ap-south-1 \
  --expression "SELECT resourceId, resourceName, tags WHERE resourceType = 'AWS::EC2::SecurityGroup'"
# Expected: {"Results": ["{\"resourceId\":\"sg-...\",...}", ...]}

# Deploy an AWS sample conformance pack from a template you downloaded/reviewed
aws configservice put-conformance-pack --region ap-south-1 --conformance-pack-name shopfast-cis \
  --template-body file://Operational-Best-Practices-for-CIS-AWS-v1.4-Level1.yaml
# Expected: {"ConformancePackArn": "arn:aws:config:ap-south-1:<YOUR_ACCOUNT_ID>:conformance-pack/shopfast-cis/..."} 💰 per evaluation
```

Lab scripts: [code/cli/config-lab.sh](code/cli/config-lab.sh), [code/cli/cleanup.sh](code/cli/cleanup.sh). Helper: [code/cli/config_report.py](code/cli/config_report.py): `report` shows failing rules and resources; `cost` estimates the monthly bill from your change rate. Try: `python3 config_report.py report --sample sample-compliance.json`.

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) builds the ShopFast Config baseline: a TLS-only versioned bucket (Glacier IR after 90 days, 7-year expiry), the recorder (all types or a list, with daily overrides), delivery channel, **10 managed rules**, automatic remediation of open SSH through `AWS-DisableIncomingSSHOnPort22` with a least-privilege role, and an EventBridge rule that sends a readable NON_COMPLIANT message to SNS.

```hcl
resource "aws_config_remediation_configuration" "restricted_ssh" {
  config_rule_name = aws_config_config_rule.managed["restricted-ssh"].name
  target_type      = "SSM_DOCUMENT"
  target_id        = "AWS-DisableIncomingSSHOnPort22"
  parameter {
    name           = "SecurityGroupIds"
    resource_value = "RESOURCE_ID"
  }
  automatic                  = true
  maximum_automatic_attempts = 3
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- Config on in **every account and every Region** (Organizations + delegated admin), history to the **log archive account**.
- SCP denies `config:StopConfigurationRecorder`, `DeleteConfigurationRecorder`, `DeleteDeliveryChannel`, `DeleteConfigRule` for everyone but the security pipeline.
- Rules start in **detect-only**, then get **automatic remediation** once the team trusts them. Remediation roles have only the permissions their runbook needs.
- Preventive first (SCPs, IAM, CloudFormation Hooks), Config as the **safety net** that catches what slipped through.

### 📈 Scalability & HA
- Fully managed and Regional; one recorder per Region scales to hundreds of thousands of resources.
- **Aggregator** gives one view across 40+ accounts; **organization conformance packs** keep every new account on the same baseline automatically.
- Remediation rate limits (`concurrent_execution_rate_percentage`, `error_percentage`) stop a bad runbook from hitting the whole estate at once.

### 👀 Monitoring & alerts
- EventBridge `Config Rules Compliance Change` → SNS/Slack for **critical** rules (SSH, public S3, CloudTrail off). Daily digest for the rest.
- CloudTrail metric filter on `StopConfigurationRecorder` (see 11.2.2).
- Security Hub score and conformance pack compliance score in the weekly security review.
- The rule `ec2-instance-managed-by-systems-manager` links Config back to SSM: no server escapes patching.

### 💰 Cost
- **The Diwali incident:** ShopFast's Config bill jumped from **$310 to $4,900** in one month. Fargate tasks scaled 10×, and every task created and deleted an **ENI** (`AWS::EC2::NetworkInterface`): ~1.6 million CIs × $0.003.
- **Fix:** exclude `AWS::EC2::NetworkInterface` in dev/staging, record it **daily** in prod, keep **continuous** for SGs, IAM, S3, RDS, KMS. Bill back to **~$380/month**.
- Estimate before you switch on: `python3 config_report.py cost --changes-per-day 4000 --resources 3000` → ~$845/month (CIs + evaluations).
- Global types in **one Region only**. Remove duplicate rules created by Security Hub *and* conformance packs checking the same thing.
- Evaluations get cheaper with volume ($0.001 → $0.0008 → $0.0005), but periodic rules × thousands of resources add up.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Thinking Config **prevents** changes | Port 22 is open for minutes until remediation | Prevent with SCP/IAM; Config detects + fixes |
| Recorder created but never **started** | No CIs, rules show "no results" | `start-configuration-recorder`; check `recording: true` |
| Bucket policy missing the Config statements | Delivery fails (`lastStatus: FAILURE`) | `GetBucketAcl`, `ListBucket`, `PutObject` for `config.amazonaws.com` with `aws:SourceAccount` |
| Global (IAM) types recorded in every Region | Paying N× for the same IAM CIs | Record global types in one Region |
| Recording everything continuously with lots of short-lived resources | Bill shock (ENIs, ECS tasks) | Exclusions or daily recording for noisy types |
| Auto-remediation with an over-powered role | A runbook bug can delete things | Least-privilege remediation role; start manual |
| Rule scoped to the wrong resource type, or the type isn't recorded | Rule says nothing / `NOT_APPLICABLE` | Record the types the rule needs (e.g. `AWS::SSM::ManagedInstanceInventory` for the SSM rule) |
| Second recorder fails to create | `MaxNumberOfConfigurationRecordersExceededException` | One customer-managed recorder per Region: import or reuse it |
| Expecting instant results | Rules evaluate minutes after a change | Use EventBridge on CloudTrail for second-level reactions |

---

## 9. 🧪 Practice lab

[Lab 3 (Real-world)](../labs.md#-lab-3-real-world-catch-it-fix-it-prove-it-aws-config) turns on a cheap recorder (5 types), adds `restricted-ssh` and `required-tags`, sees the Lab 2 security group go **NON_COMPLIANT**, fixes it with an SSM Automation remediation, and reads the SG's timeline with the CloudTrail link. Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **The company needs a history of how every security group was configured over the last year, and whether it was compliant.** AWS Config (recorder + rules); history in S3; timeline in the console. Add CloudTrail for "who".
2. **Any S3 bucket that becomes public must be fixed automatically within minutes.** Config rule `s3-bucket-public-read-prohibited` (and write) with **automatic remediation** using `AWS-DisableS3BucketPublicReadWrite`; better still, account-level S3 Block Public Access (preventive).
3. **Security needs one compliance view across 30 accounts and 4 Regions.** A Config **aggregator** in the security account (Organizations-based), plus organization conformance packs.
4. **The Config bill tripled after moving to Fargate. Why, and what do you do?** Each task's ENI creates CIs. Exclude `AWS::EC2::NetworkInterface` or record it daily; keep continuous recording for security-relevant types.
5. **CloudTrail vs Config in one sentence each?** CloudTrail: who made which API call, when, from where. Config: what each resource's configuration is and was, and whether it complies with your rules.

---

## 11. 📝 Cheat sheet

- Recorder (1 per Region) → CIs → delivery channel (S3) → rules → compliance → remediation (SSM Automation).
- Continuous CI $0.003, daily CI $0.012, evaluations $0.001 → $0.0008 → $0.0005.
- Managed rules (hundreds), custom rules (Lambda or Guard), change-triggered or periodic.
- Conformance packs (CIS, PCI, NIST…), aggregators (multi-account), advanced queries (SQL, free).
- Detective, not preventive. Global types in one Region. Watch noisy types.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next:** the [practice labs](../labs.md) put all three services together on one incident.
