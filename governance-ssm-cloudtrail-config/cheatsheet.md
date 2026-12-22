# 11.2 SSM, CloudTrail & Config: Cheat sheet

| | |
|---|---|
| **Level** | Quick revision (all levels) |
| **Prerequisites** | The three concept notes |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Recall the three services, their limits, prices, CLI commands and exam cues in 5 minutes |

---

## 🧠 One line each

| Service | Analogy | Answers | Remember |
|---|---|---|---|
| **Systems Manager** | Estate office with an intercom to every flat | "**Do** it on my servers" | Agent + Role + Network (**A-R-N**); Session Manager = no SSH; Patch Manager; Parameter Store; Automation |
| **CloudTrail** | Gate register + CCTV | "**Who** did what, when, from where?" | Event history 90 days free; trail → S3; multi-Region; **log file validation** |
| **AWS Config** | Building inspector with a photo album | "**What** is it, what was it, is it **compliant**?" | Recorder → CIs → rules → remediation; **detective**, not preventive |

## 🔢 Numbers that show up in exams and incidents

| Item | Value |
|---|---|
| SSM endpoints a private node needs | `ssm`, `ssmmessages`, `ec2messages` (443) |
| Parameter Store standard / advanced size | **4 KB** / **8 KB** |
| Parameters per Region | **10,000** standard / **100,000** advanced |
| Session Manager idle timeout | 1–60 minutes (default 20) |
| CloudTrail event history | **90 days**, management events, per Region |
| `LookupEvents` throttle | **2 requests/second** per account per Region, 50 results per page |
| Trails per Region | **5** |
| Log delivery to S3 | about every **5 minutes** (usually within ~5, up to ~15) |
| Digest files (validation) | every **hour** |
| Global service events (IAM, STS, CloudFront) | logged in **us-east-1** |
| Config recorders | **1** customer-managed per account per Region |
| Config periodic rule frequency | 1, 3, 6, 12 or 24 hours |
| REQUIRED_TAGS rule | up to **6** tag keys |

## 💰 Prices (ap-south-1, Dec 2026)

| Item | Price |
|---|---|
| Session Manager, Run Command, Patch Manager, State Manager, Inventory **on EC2** | **Free** |
| Standard parameters | **Free** |
| Advanced parameter | $0.05/month (+ $0.05 per 10k API calls) |
| Higher-throughput Parameter Store API | $0.05 per 10,000 calls |
| Automation | **$0.002 per step** + $0.00003/s for `aws:executeScript` (free tier ended 31 Dec 2025) |
| Hybrid/multicloud nodes (since 30 Sep 2026) | $0.05 per session, $0.002 per Run Command; no per-node tier fee |
| Just-in-time node access | $0.0137 per node-hour (first 72,000 h) |
| CloudTrail event history | **Free** |
| Management events, first trail copy / extra copies | **Free** / $2.00 per 100,000 |
| Data events, network activity events | $0.10 per 100,000 |
| Insights | $0.35 per 100,000 management events analysed (per insight type) |
| CloudTrail Lake | $0.75/GB (1-year extendable) or $2.50/GB (7-year, first 5 TB); queries $0.005/GB |
| Config item, continuous / daily | **$0.003** / **$0.012** |
| Config rule evaluations | $0.001 (first 100k) → $0.0008 (next 400k) → $0.0005 |

## 🛠️ CLI you will actually type

```bash
# Systems Manager
aws ssm describe-instance-information --query 'InstanceInformationList[].[InstanceId,PingStatus]' --output table
aws ssm start-session --target i-0abc123def4567890
aws ssm send-command --document-name AWS-RunShellScript --targets Key=tag:Service,Values=orders-api \
  --max-concurrency 10% --max-errors 5% --parameters 'commands=["uptime"]'
aws ssm get-parameters-by-path --path /shopfast/prod/orders-api --with-decryption
aws ssm send-command --document-name AWS-RunPatchBaseline --targets Key=tag:Patch\ Group,Values=shopfast-al2023 --parameters Operation=Scan

# CloudTrail
aws cloudtrail lookup-events --lookup-attributes AttributeKey=EventName,AttributeValue=AuthorizeSecurityGroupIngress --max-results 5
aws cloudtrail lookup-events --lookup-attributes AttributeKey=ResourceName,AttributeValue=sg-0payments0123456
aws cloudtrail get-trail-status --name shopfast-audit --query IsLogging
aws cloudtrail validate-logs --trail-arn <TRAIL_ARN> --start-time 2026-12-21T00:00:00Z

# AWS Config
aws configservice describe-configuration-recorder-status
aws configservice describe-compliance-by-config-rule --query 'ComplianceByConfigRules[].[ConfigRuleName,Compliance.ComplianceType]'
aws configservice get-resource-config-history --resource-type AWS::EC2::SecurityGroup --resource-id <SG_ID>
aws configservice start-remediation-execution --config-rule-name <RULE> --resource-keys resourceType=AWS::EC2::SecurityGroup,resourceId=<SG_ID>
aws configservice select-resource-config --expression "SELECT resourceId WHERE resourceType = 'AWS::EC2::Instance'"
```

## ✅ Best practices (ShopFast baseline)

1. **No SSH anywhere:** Session Manager + DHMC + IMDSv2; port 22 closed; session logs to CloudWatch Logs with KMS.
2. **Patch Sunday:** baseline + `Patch Group` tag + maintenance window, 25 % at a time, 10 % error stop.
3. **Config by path:** `/shopfast/<env>/<service>/KEY` in Parameter Store; secrets that rotate go to Secrets Manager.
4. **One organization trail**, multi-Region, SSE-KMS, **log file validation**, versioned bucket in a log archive account, Object Lock.
5. **Protect the auditors:** SCP denies `StopLogging`, `DeleteTrail`, `StopConfigurationRecorder`; alarms on attempts.
6. **React in seconds** with EventBridge (`AWS API Call via CloudTrail`), in minutes with metric filters and Config rules.
7. **Config everywhere**, continuous for security types, daily or excluded for noisy types, global types in one Region, aggregator in the security account.
8. **Remediate gradually:** manual first, automatic once trusted, least-privilege remediation roles.

## 🎯 Exam cues

| If the question says… | Think… |
|---|---|
| "Without opening port 22 / without a bastion" | **Session Manager** |
| "Patch hundreds of instances on a schedule, report compliance" | **Patch Manager** + maintenance windows |
| "Store config values / AMI IDs, free" | **Parameter Store** (public parameters for AMIs) |
| "Who deleted / modified / terminated…?" | **CloudTrail** |
| "Prove logs were not tampered with" | **Log file integrity validation** (+ Object Lock) |
| "All accounts in the organization, users can't disable it" | **Organization trail** + SCP |
| "Who read objects in this bucket?" | CloudTrail **data events** |
| "Configuration history / compliance over time / drift" | **AWS Config** |
| "Automatically fix non-compliant resources" | Config rule + **SSM Automation remediation** |
| "Compliance across accounts and Regions in one place" | Config **aggregator** (+ conformance packs) |
| "Detect unusual API activity" | **CloudTrail Insights** (or GuardDuty for threats) |
