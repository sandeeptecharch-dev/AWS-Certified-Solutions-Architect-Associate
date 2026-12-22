# 11.5 Amazon Inspector & Amazon GuardDuty: weak locks and night-time intruders

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | EC2, containers and Lambda in one line each; [11.2 Systems Manager, CloudTrail, Config](../02-governance-ssm-cloudtrail-config/README.md); IAM roles |
| **Estimated cost** | Both services are free to try: Inspector **15 days**, GuardDuty **30 days** (per account and Region). Labs cost a few cents if you clean up |
| **Learning outcomes** | Explain the difference between a **vulnerability** and a **threat**; switch both services on without a surprise bill; fix findings in the right order; contain a hacked server; connect the two lists |

> ⚠️ All code here was checked offline only (`terraform validate`, `shellcheck`, Python on sample data). It has not been run on a live AWS account. Prices are for **ap-south-1 (Mumbai)**, checked **22 December 2026**.

---

## 🎯 The story

> **21 December, 3:07 AM.** ShopFast's `order-export-1` server starts looking up a Bitcoin mining domain.
> **GuardDuty** raises a High finding, and an automatic responder cuts the server off the network. Seven minutes after the first lookup, the server's stolen credentials are used from an unknown IP address.
>
> How did the attacker get in? Through Log4j 2.14.1, a library with a famous hole. **Inspector had reported it 20 days earlier.** It was one line in a long list, and nobody owned the list.

Both tools did their job. The process between them was missing. This lesson builds that process.

*(ShopFast is a fictional company. The CVE and the finding types are real.)*

---

## 🧠 One analogy for both

ShopFast's AWS account is a **gated housing society**.

| | Amazon Inspector | Amazon GuardDuty |
|---|---|---|
| Who | The **lock auditor** with a recall list of faulty lock models | The **night watchman** who watches the gate register, CCTV and intercom |
| Asks | "Which doors have a **weak lock**?" | "Is somebody **inside who should not be**?" |
| Works | Before the burglary | During the burglary |
| Looks at | Software, libraries, open ports | Behaviour: API calls, network traffic, DNS lookups |
| Finding | "Flat 302 has a recalled lock. Replace it with model 2.15" | "Someone is carrying boxes out of flat 302 at 3 AM" |
| Who fixes it | Developers and platform team: **patch** | On-call and security: **contain** |

> 🔑 **Inspector = vulnerability** (a weakness that *could* be used). **GuardDuty = threat** (something *is happening*). Neither one blocks anything by itself.

---

## 🗺️ Where they sit in ShopFast

```mermaid
flowchart LR
  subgraph Workloads
    EC2["EC2: order-export"]
    ECR["ECR images → ECS/EKS"]
    LAM["Lambda: invoice-mailer"]
  end
  subgraph Logs["Logs AWS already has"]
    CT["CloudTrail events"]
    FL["VPC Flow Logs"]
    DNS["DNS query logs"]
  end
  EC2 & ECR & LAM -->|"packages, ports"| INS["Amazon Inspector<br/>weak locks"]
  Workloads -.->|"behaviour"| Logs
  Logs --> GD["Amazon GuardDuty<br/>intruders"]
  INS -->|"findings"| EB["EventBridge"]
  GD -->|"findings"| EB
  EB --> SNS["SNS → on-call"]
  EB --> FIX["Lambda responder<br/>isolate the instance"]
  INS & GD --> SH["Security Hub<br/>one list (next lesson)"]
```

---

## 📚 Reading path

| Step | Read | You learn | Time |
|---|---|---|---|
| 1 | [01-amazon-inspector/notes.md](01-amazon-inspector/notes.md) | Scanning EC2, ECR and Lambda; which finding to fix first; keeping re-scan costs low | 25 min |
| 2 | [02-amazon-guardduty/notes.md](02-amazon-guardduty/notes.md) | Data sources, finding types, protection plans; containing a hacked instance | 30 min |
| 3 | [labs.md](labs.md) | 3 labs: find old libraries, get an alert, contain a (safe) real finding | 90 min + waiting |
| 4 | [solutions.md](solutions.md) | Answers, with the reasons | 15 min |
| 5 | [cheatsheet.md](cheatsheet.md) | Limits, prices, commands, exam cues | 5 min |

## 📁 Folder

```
05-inspector-guardduty/
├── README.md
├── 01-amazon-inspector/
│   ├── notes.md
│   └── code/  terraform/ (scanning, ECR rules, alerts)   cli/ (lab scripts, inspector_triage.py)
├── 02-amazon-guardduty/
│   ├── notes.md
│   └── code/  terraform/ (detector, export, responder)   cli/ (lab scripts, guardduty_triage.py)
├── labs.md   solutions.md   cheatsheet.md
└── (linkedin-post.md, linkedin-image.svg/.png ship in the lesson zip)
```

---

## ⚖️ Which security service answers which question?

| Question | Service |
|---|---|
| Does my software have known holes? | **Inspector** |
| Is someone attacking me or already inside? | **GuardDuty** |
| Is a resource configured against our rules? | **AWS Config** ([11.2](../02-governance-ssm-cloudtrail-config/03-aws-config/notes.md)) |
| Who made this API call? | **CloudTrail** ([11.2](../02-governance-ssm-cloudtrail-config/02-cloudtrail/notes.md)) |
| Block SQL injection, bots and DDoS at the door | **WAF** and **Shield** |
| Filter traffic leaving the VPC by domain | **Network Firewall** |
| Where is personal data stored in S3? | **Macie** |
| One list of findings from all of them | **Security Hub** |
| How did the attack unfold, step by step? | **Detective** |

> 💡 Exam trap: **AWS Config** checks *settings*, **Inspector** checks *software*, **GuardDuty** checks *behaviour*.

**Next topic:** [11.6 Security Hub and Detective](../06-security-hub-detective/notes.md). ShopFast now has two lists of findings in two consoles. Security Hub puts them in one place, and Detective shows how the 3 AM attack unfolded.
