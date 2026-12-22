# 11.6 Security Hub & Detective: Cheat sheet

| | |
|---|---|
| **Level** | Quick revision (all levels) |
| **Prerequisites** | [notes.md](notes.md) |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Recall both services, their limits, prices, commands and exam cues in 5 minutes |

---

## 🧠 One line each

| Service | Analogy | Question it answers |
|---|---|---|
| **GuardDuty** | CCTV guard | Is someone attacking us? |
| **Inspector** | Lock inspector | Which software is weak? |
| **AWS Config** | Building inspector | Does this resource follow our rules? |
| **Security Hub** | One complaint board | What should we fix first? |
| **Detective** | The detective | What really happened? |

## 🏷️ Three names

| Name | Key point |
|---|---|
| **Security Hub CSPM** | Standards and checks, ASFF format, needs AWS Config, pay per check |
| **Security Hub** core plan | Unified console, OCSF format, no extra charge |
| **Security Hub Essentials** | Exposure findings and attack paths, includes CSPM, pay per resource |

## 🔢 Numbers

| Item | Value |
|---|---|
| Active findings kept (CSPM) | **90 days** after the last update |
| Archived findings kept (CSPM) | **30 days** |
| Automation rules (CSPM) | **100** per administrator account |
| Findings per import call | **100**, up to 240 KB each |
| Detective history | up to **1 year**, from the day you enable it |
| Detective baseline | about **2 weeks** |
| Detective investigation window | **3 hours to 30 days**, IAM users and roles only |
| Finding group created | within **48 hours** |
| Detective member accounts | **1,200** per graph |
| Detective stops ingesting | above **15 TB per day** |

## 💰 Prices (ap-south-1, checked 22 Dec 2026)

| Item | Price |
|---|---|
| CSPM check | $0.001 → $0.0008 → $0.0005 |
| Ingested finding | 10,000 a month free, then $0.00003 |
| Essentials | about $4.16 per EC2 a month |
| Detective | $2.50 → $1.25 → $0.63 → $0.31 per GB |
| Trials | 30 days each, per account and Region |

## 💻 Commands

```bash
aws securityhub describe-hub                                                  # is CSPM on?
aws securityhub enable-security-hub --no-enable-default-standards             # turn CSPM on, choose standards yourself
aws securityhub enable-security-hub-v2 --security-hub-plan SECURITYHUB        # free core plan
aws securityhub get-enabled-standards                                         # which standards are on?
aws securityhub get-findings --filters file://filters.json                    # search findings
aws securityhub batch-update-findings ... --workflow Status=NOTIFIED          # "I own this"
aws detective list-graphs                                                     # is Detective on?
aws detective start-investigation --graph-arn <GRAPH_ARN> --entity-arn <ROLE_ARN> \
  --scope-start-time <START> --scope-end-time <END>                           # check a role
aws detective list-indicators --graph-arn <GRAPH_ARN> --investigation-id <ID> # signs of compromise
aws detective delete-graph --graph-arn <GRAPH_ARN>                            # 🧹 stops billing, deletes history
```

## 📡 EventBridge detail types

| Event | Detail type |
|---|---|
| CSPM finding created or updated | `Security Hub Findings - Imported` |
| Someone clicked a custom action | `Security Hub Findings - Custom Action` |
| New Security Hub (OCSF) finding | `Findings Imported V2` |

## 🎓 Exam cues

| The question says… | Answer |
|---|---|
| "single view of findings across accounts" | **Security Hub** |
| "check against CIS or PCI DSS" | **Security Hub CSPM** |
| "root cause", "investigate", "visualize behavior over time" | **Detective** |
| "detect threats from logs", "malicious IP" | **GuardDuty** |
| "software vulnerabilities, CVEs" | **Inspector** |
| "find personal data in S3" | **Macie** |

## ✅ Best practices

- Turn on Config first, then CSPM with FSBP, then more standards.
- Use one security account as administrator for GuardDuty, Security Hub and Detective.
- Group by resource. A threat plus a weakness on the same resource comes first.
- Page only for CRITICAL + NEW + ACTIVE. Suppress only accepted risks, with a note.
- Turn on Detective in prod **before** an incident. Watch the Usage page in the trial.
- Incident order: **revoke → isolate → snapshot → investigate → fix → RESOLVED**.
