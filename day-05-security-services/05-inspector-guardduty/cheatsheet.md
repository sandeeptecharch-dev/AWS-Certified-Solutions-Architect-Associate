# 11.5 Inspector & GuardDuty: Cheat sheet

| | |
|---|---|
| **Level** | Quick revision (all levels) |
| **Prerequisites** | Both concept notes |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Recall the two services, limits, prices, commands and exam cues in 5 minutes |

---

## 🧠 One line each

| | Amazon Inspector | Amazon GuardDuty |
|---|---|---|
| Analogy | Lock auditor with a recall list | Night watchman |
| Finds | **Vulnerabilities** (weak locks) | **Threats** (intruders) |
| Looks at | EC2, ECR images, Lambda, open network paths | CloudTrail events, VPC Flow Logs, DNS logs + protection plans |
| Fixes or blocks? | No: patch with SSM, rebuild images | No: EventBridge → Lambda |
| Needs an agent? | EC2: SSM Agent, or agentless (snapshots) | No; only Runtime Monitoring uses one |

## 🔢 Numbers

| Item | Value |
|---|---|
| Free trial | Inspector **15 days**, GuardDuty **30 days** per account and Region |
| Inspector severity (CVSS) | Critical 9.0+, High 7.0–8.9, Medium 4.0–6.9, Low 0.1–3.9 |
| GuardDuty severity | Critical 9.0–10, High 7.0–8.9, Medium 4.0–6.9, Low 1.0–3.9 |
| Inspector EC2 checks | Agent: about every 30 min; agentless: 24 h; network paths: 12 h |
| ECR re-scan duration default | **7 days** if ECR scanning was activated from 15 Oct 2026; 14 or 90 days for older activations |
| Lambda scanning | `$LATEST`, used or updated in the last **90 days** |
| Closed Inspector findings | Deleted after 30 days (3 days if the resource is gone) |
| GuardDuty findings | Kept **90 days**; export to S3 for longer |
| GuardDuty repeat findings to EventBridge | 15 min, 1 h or **6 h** (default); new ones near real time |
| Detectors | 1 per account per Region |

## 💰 Prices (ap-south-1, AWS Price List, checked 22 Dec 2026)

| Inspector | Price |
|---|---|
| EC2, agent-based | $0.0021/hour (~$1.51/month) |
| EC2, agentless | $0.00289/hour (~$2.08/month) + snapshots |
| Lambda, standard | $0.0005/hour (~$0.36/month) |
| ECR image, first scan / re-scan | $0.11 / $0.01 |
| Image scan in CI/CD | $0.03 (first 25 per account free) |
| CIS check | $0.03 per instance per run |

| GuardDuty | Price |
|---|---|
| CloudTrail management events | $4.40 per million |
| VPC Flow + DNS logs | $1.10/GB (first 500 GB), then $0.55, $0.28, $0.17 |
| S3 Protection | $1.00 per million events (first 500 M), then $0.50 |
| EKS audit logs | $2.21 per million (first 100 M) |
| Runtime Monitoring | $1.81 per vCPU-month (first 500), then $0.91 |
| RDS Protection | $1.19 per vCPU-month; Aurora Serverless v2 $0.30 per ACU |
| Malware: EBS / S3 | $0.04/GB / $0.1125/GB + $0.271 per 1,000 objects (S3: 1,000 requests + 1 GB free per month) |

## 💻 Commands

```bash
aws inspector2 batch-get-account-status                                   # what is on?
aws inspector2 enable --resource-types EC2 ECR LAMBDA                     # turn on 💰
aws inspector2 list-coverage                                              # what is (not) scanned?
aws inspector2 list-findings --filter-criteria file://filter.json         # findings
aws ecr get-registry-scanning-configuration                               # ECR rules
aws guardduty list-detectors                                              # is it on here?
aws guardduty create-sample-findings --detector-id <ID>                   # test the alarm
aws guardduty get-usage-statistics --detector-id <ID> \
  --usage-statistic-type SUM_BY_FEATURES --usage-criteria '{"Features":["CLOUD_TRAIL","FLOW_LOGS"]}'
python3 inspector_triage.py rank --file findings.json                     # what first?
python3 guardduty_triage.py correlate --file gd.json --inspector insp.json # threat + open door
```

## ✅ Best practices

1. Both services in every account and Region, run by a delegated administrator.
2. Fix order: **exploit + fix + running**. Not "highest number first".
3. Alert on GuardDuty ≥ 7; test the alert monthly with a sample finding.
4. Contain: tag → quarantine SG → snapshot → **revoke role sessions** → rebuild. Never terminate first.
5. Scan images in CI. Continuous scanning for prod images only.
6. Check the **Usage** page before a trial ends.
7. Suspend GuardDuty instead of disabling it: disabling deletes all findings.

## 🎤 Exam cues

| The question says… | Answer |
|---|---|
| "software vulnerabilities", "CVE", "container image scanning" | **Inspector** |
| "crypto mining", "compromised instance", "unusual API calls" | **GuardDuty** |
| "without enabling VPC Flow Logs" | GuardDuty reads its own copy |
| "automatically isolate" | GuardDuty → EventBridge → Lambda |
| "compliant configuration" | AWS Config |
| "personal data in S3" | Macie |
| "one place for all findings" | Security Hub |
| "root cause of a finding" | Detective |
