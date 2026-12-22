# 11.5.1 Amazon Inspector: the lock auditor with a recall list

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [Topic README](../README.md); what a container image and a Lambda function are; [Systems Manager](../../02-governance-ssm-cloudtrail-config/01-systems-manager/notes.md) (the SSM Agent) |
| **Estimated cost** | 💰 Mumbai, checked 22 Dec 2026: EC2 **$0.0021/instance-hour** (~$1.51/month), Lambda **$0.0005/function-hour** (~$0.36/month), ECR **$0.11 per image pushed + $0.01 per re-scan**. First **15 days free** |
| **Learning outcomes** | Explain CVE, CVSS and EPSS; choose agent-based or agentless scanning; set ECR scanning per repository; fix findings in the right order; stop bad images in CI/CD |

> ⚠️ Code in this folder was checked offline only. It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> On 1 December, Inspector reported **CVE-2021-44228 (Log4Shell)** on ShopFast's `order-export-1` server: Critical, exploit known, fix available.
> The team had hundreds of open findings, sorted by date. Nobody read down to that line. **20 days later an attacker used exactly that hole.**
> Finding a weakness is the easy half. Knowing **which one to fix today** is the skill.

---

## 2. 🧠 Simple analogy

A lock company announces: "Model 2.14 opens with a hairpin. Replace it with model 2.15."

| Housing society | Amazon Inspector |
|---|---|
| The public **recall list** of faulty lock models | The **CVE** database (Common Vulnerabilities and Exposures) |
| The auditor's list of **every lock in every flat** | The **software inventory** of your servers, images and functions |
| A new recall comes out: the auditor checks his list, no need to visit again | A new CVE comes out: Inspector **re-checks automatically** |
| "Flat 302, model 2.14, replace with 2.15" | A **finding**: resource, package, version, fixed version |
| "The back gate can be opened from the street" | A **network reachability** finding |
| He writes a report. He does **not** change the lock | Inspector **finds**. You patch |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Vulnerability:** a known weakness in software. Each public one has a **CVE ID**, like `CVE-2021-44228`.
- **Amazon Inspector:** a managed service that keeps checking your workloads for these weaknesses. You switch it on; there is no scan to schedule.
- **What it scans on AWS:**

| Resource | What it looks for | When it scans |
|---|---|---|
| **EC2** instances | OS packages, language packages, open network paths | New instance, new software, new CVE; network paths every 12 hours |
| **ECR** container images | OS and language packages inside the image | On push, and again when a relevant CVE appears (continuous mode) |
| **Lambda** functions | Libraries in the function and its layers | On deploy, on update, on a new CVE |

- **Finding states:** `ACTIVE` → you patch → `CLOSED` automatically at the next check. `SUPPRESSED` = you decided to accept it.
- **Severity:** Critical 9.0+, High 7.0–8.9, Medium 4.0–6.9, Low 0.1–3.9.

### 🟡 Intermediate

**EC2: two ways to look inside**

| | Agent-based | Agentless |
|---|---|---|
| How | The **SSM Agent** reports installed software | Inspector takes an **EBS snapshot** and reads it |
| Speed | Inventory checked about every 30 minutes | Every 24 hours |
| Needs | Instance managed by Systems Manager | EBS-backed instance, nothing installed |
| Mumbai price | $0.0021/hour | $0.00289/hour + snapshot storage |

- **Hybrid mode** uses the agent where it can and snapshots for the rest. ShopFast uses hybrid, so no server is invisible.
- Since May 2026 you can opt in to the new **Inspector VM Scanner**, which detects more software with less CPU, at the same price.

**ECR: basic or enhanced**

| | Basic scanning | Enhanced scanning (Inspector) |
|---|---|---|
| Finds | OS packages | OS **and** language packages (pip, npm, Maven, Go…) |
| Re-scans on a new CVE | No | Yes, in continuous mode |
| Paid through | ECR | Inspector |

- Choose per repository: **continuous** (production) or **scan on push** (dev).
- **Re-scan duration:** how long an image stays under watch. Accounts that switched ECR scanning on from **15 October 2026** start at **7 days** since last use; earlier ones at 14 or 90 days. **Check yours.**

**Lambda**

- **Standard scanning** checks libraries. **Code scanning** checks your own code for bugs and leaked secrets.
- ⚠️ Code scanning is **not available in Mumbai** (Singapore has it). Check the Regions page before you promise it.
- Only `$LATEST`, only functions used or updated in the last **90 days**, and **not** functions encrypted with a customer managed KMS key.

### 🔴 Advanced

**Three numbers, three questions**

| Number | Question | Example: Log4Shell |
|---|---|---|
| **CVSS** (0–10) | How bad is it, in theory? | 10.0 |
| **Inspector score** (0–10) | How bad is it **here**, given your network and setup? | Can be lower if the network path is closed |
| **EPSS** (0–1) | How likely is an attack in the **next 30 days**? | Very high |

ShopFast's order of work, used by [inspector_triage.py](code/cli/inspector_triage.py):

| Priority | Rule | Fix within |
|---|---|---|
| **P1** | Critical/High **+** exploit known **+** fix exists **+** running | 48 hours |
| **P2** | Critical/High **+** fix exists **+** running | 7 days |
| **P3** | Critical/High, but not running or no fix yet | Next sprint; or delete the image |
| **P4** | The rest | With normal updates |

- **"Running" for images:** findings show how many ECS tasks and EKS pods use an image (`inUseCount`). An unused image is a clean-up job, not an emergency.
- **SBOM** (Software Bill of Materials): the full parts list of your software. Inspector exports it to S3. Next time a famous library breaks, you search the list in minutes.
- **CI/CD scans** stop a bad image **before** it reaches ECR (section 6d).
- **CIS checks:** test servers against the Center for Internet Security hardening guide, $0.03 per instance per run.
- **Beyond AWS (2026):** Inspector can also scan virtual machines, images and functions in Azure and Google Cloud.
- **Organizations:** one **delegated administrator** account turns Inspector on for every account and sees every finding.

---

## 4. 🗺️ Architecture diagram

```mermaid
flowchart LR
  DEV["Developer push"] --> CI["GitHub Actions<br/>build + Inspector scan"]
  CI -->|"critical found: STOP"| DEV
  CI -->|"clean"| ECR["ECR<br/>shopfast/prod/checkout-api"]
  ECR --> ECS["ECS / EKS"]
  ECR --> INS["Amazon Inspector"]
  EC2["EC2: order-export"] -->|"SSM Agent or snapshot"| INS
  LAM["Lambda: invoice-mailer"] --> INS
  CVE["New CVE published"] --> INS
  INS --> EB["EventBridge<br/>critical + exploit + fix"]
  EB --> SNS["SNS → on-call"]
  INS --> SH["Security Hub"]
```

---

## 5. ⚖️ When to use / when NOT to use

| Need | Use | Not this |
|---|---|---|
| Known holes in OS packages and libraries, all the time | **Inspector** | A yearly penetration test alone |
| Install the patches | **Systems Manager Patch Manager** | Inspector (it only reports) |
| Someone is mining crypto on my server | **GuardDuty** | Inspector (it does not watch behaviour) |
| Block a request that carries an exploit | **WAF** | Inspector |
| "Is this bucket public?" | **AWS Config** / Security Hub | Inspector |
| Quick free check of one image on a laptop | An open-source scanner such as Trivy | Turning on Inspector for that alone |
| Simple OS-only image check, no re-scans | **ECR basic scanning** | Enhanced scanning on every dev repository |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **Amazon Inspector → Get started → Activate**. By default this scans EC2, ECR **and** Lambda, so read the cost box first.
2. **Settings → EC2 scanning:** choose **Hybrid**.
3. **Amazon ECR → Private registry → Scanning:** Enhanced. Continuous for `shopfast/prod/*`, on push for `shopfast/dev/*`.
4. **Findings → By vulnerability:** add the filters *Exploit available = Yes* and *Fix available = Yes*.

### 6b. AWS CLI 🟡

```bash
# What is switched on in this account and Region?
aws inspector2 batch-get-account-status --region ap-south-1 \
  --query 'accounts[0].resourceState.{ec2:ec2.status,ecr:ecr.status,lambda:lambda.status}'
# Expected: {"ec2": "DISABLED", "ecr": "ENABLED", "lambda": "ENABLED"}

# How many free trial days are left?
aws inspector2 batch-get-free-trial-info --region ap-south-1 --account-ids <YOUR_ACCOUNT_ID>
# Expected: a list with type (EC2, ECR, LAMBDA), start, end and status ACTIVE or INACTIVE

# Turn on ECR and Lambda scanning 💰 (every image pushed, every recently used function)
aws inspector2 enable --region ap-south-1 --resource-types ECR LAMBDA
# Expected: "status": "ENABLING"

# Which resources are NOT being scanned, and why?
aws inspector2 list-coverage --region ap-south-1 \
  --filter-criteria '{"scanStatusCode":[{"comparison":"EQUALS","value":"INACTIVE"}]}' \
  --query 'coveredResources[].[resourceId,scanStatus.reason]' --output table
# Expected: rows like | i-0abc123def4567890 | UNMANAGED_EC2_INSTANCE |

# The findings that matter most: active, critical, exploit known, fix available
aws inspector2 list-findings --region ap-south-1 --filter-criteria '{
  "findingStatus":[{"comparison":"EQUALS","value":"ACTIVE"}],
  "severity":[{"comparison":"EQUALS","value":"CRITICAL"}],
  "exploitAvailable":[{"comparison":"EQUALS","value":"YES"}],
  "fixAvailable":[{"comparison":"EQUALS","value":"YES"}]}' \
  --query 'findings[].[title,resources[0].id]' --output text
# Expected: CVE-2021-44228 - org.apache.logging.log4j:log4j-core   i-0abc123def4567890

# How long are images kept under watch? (💰 longer = more re-scans)
aws inspector2 get-configuration --region ap-south-1 --query 'ecrConfiguration.rescanDurationState'
# Expected: {"rescanDuration": "DAYS_7", "status": "SUCCESS", ...}
```

Rank any saved list by real risk (works on the sample, no AWS needed):

```bash
cd code/cli
python3 inspector_triage.py rank --file sample-inspector-findings.json
# Expected (shortened):
# P1 CRITICAL 10.0 0.94 YES CVE-2021-44228 order-export-1                  log4j-core 2.14.1 -> 2.15.0
# P1 HIGH      7.5 0.94 YES CVE-2023-44487 shopfast/prod/checkout-api:v412 golang.org/x/net 0.15.0 -> 0.17.0
# P3 CRITICAL  9.8 0.26 NO  CVE-2023-38545 shopfast/dev/load-test:2025-08  curl 7.88.1 -> 8.4.0
```

> 👀 Look at the last two lines. A **High** is above a **Critical**: the High runs on 24 checkout tasks and has a public exploit, the Critical sits in an unused image.

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) turns Inspector on, sets continuous scanning for prod images and on-push for dev, suppresses accepted CVEs **with a written reason**, and alerts only on critical + exploitable + fixable findings.

```hcl
resource "aws_cloudwatch_event_rule" "urgent" {
  name = "${var.project}-inspector-urgent"
  event_pattern = jsonencode({
    source        = ["aws.inspector2"]
    "detail-type" = ["Inspector2 Finding"]
    detail = {
      status           = ["ACTIVE"]
      severity         = ["CRITICAL"]
      exploitAvailable = ["YES"]
      fixAvailable     = ["YES", "PARTIAL"]
    }
  })
}
```

### 6d. Stop bad images in the pipeline 🔴

```yaml
# GitHub Actions: scan the image before it is pushed to ECR (💰 $0.03 per scan)
- name: Scan image with Amazon Inspector
  id: inspector
  uses: aws-actions/vulnerability-scan-github-action-for-amazon-inspector@v1 # pin to a commit SHA in prod
  with:
    artifact_type: container
    artifact_path: checkout-api:${{ github.sha }}
    critical_threshold: 1
    high_threshold: 5
- name: Stop on too many findings
  if: steps.inspector.outputs.vulnerability_threshold_exceeded == 1
  run: exit 1
```

The job signs in with an **IAM role through OIDC** (short-lived credentials), never with stored access keys.

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- On in **every account and Region in use**, managed by the security account (delegated administrator).
- Each finding has an **owner**: the `Owner` tag on the resource decides whose ticket queue it lands in.
- Suppression rules need a reason and a review date. A suppressed finding is an accepted risk, not a fixed one.
- Images are **rebuilt** from a patched base, not patched while running.

### 📈 Scalability & HA
- Fully managed and Regional: nothing to size, nothing to patch.
- A scan never sits in the request path, so Inspector cannot slow down or break checkout.
- New accounts are covered automatically through the Organizations setting.

### 👀 Monitoring & alerts
- EventBridge → on-call **only** for P1. Everything else goes to the weekly list.
- Watch **coverage**, not only findings: "0 findings" can mean "0 scanned".
- Weekly number for the team: **age of the oldest P1**. The goal is under 48 hours.

### 💰 Cost
Illustrative month, calculated with `inspector_triage.py cost`:

| | Before | After |
|---|---|---|
| 380 EC2 instances | $575 | $575 |
| 45 Lambda functions | $16 | $16 |
| Images pushed | 6,000 × $0.11 = $660 | 900 × $0.11 = $99 |
| Re-scans | 240,000 × $0.01 = **$2,400** | 9,000 × $0.01 = $90 |
| CI/CD scans | none | 6,000 × $0.03 = $180 |
| **Total** | **$3,651** | **$960** |

- **What was wrong:** every pull request pushed an image to ECR, and all of them were re-scanned for 90 days.
- **The fix:** scan pull requests in CI for $0.03, push only release images, continuous mode for prod only, re-scan duration 7 days, and an ECR **lifecycle policy** that deletes old images.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Sorting by severity only | Unused images first, exploited ones later | Exploit + running + fix (the P1 rule) |
| Expecting Inspector to patch | Findings stay open for months | Patch Manager for servers, rebuild for images |
| "0 findings, we are safe" | The instance was never scanned (`UNMANAGED_EC2_INSTANCE`) | Check `list-coverage`; use hybrid mode |
| Continuous scanning on every repository | Re-scan bill grows with every image | Continuous for prod, on push for dev |
| Changing ECR scanning rules by CLI or Terraform | The call **replaces** all rules of the registry | Read them first, manage them in one place |
| Lambda uses a customer managed KMS key | The function is not scanned | Scan the package in CI |
| Patching a running container | The next task starts from the old image | Rebuild, push, redeploy |
| Turning Inspector off "for a while" | Findings are removed after 24 hours | Export a report first |

---

## 9. 🧪 Practice lab

[Lab 1 (Easy)](../labs.md#-lab-1-easy-find-the-weak-locks-inspector): deploy a function with a 2018 library, let Inspector find it, fix it, and watch the finding close.

---

## 10. 🎤 Interview & certification questions

1. **A company must find software vulnerabilities on EC2 and in container images continuously, with little effort. What do you choose?** Amazon Inspector: automatic scans, re-scans when new CVEs appear.
2. **Inspector shows no findings for 40 instances. Are they safe?** Not proven. Check coverage: without the SSM Agent, an instance role or hybrid mode, they are not scanned.
3. **You have 900 Critical and High findings. Where do you start?** Exploit known, fix available, running now. Use EPSS as the tie-breaker. Delete unused images.
4. **How do you stop vulnerable images from reaching production?** Scan in the pipeline and fail the build above a threshold. Keep continuous scanning in ECR for CVEs published later.
5. **Inspector or AWS Config for "port 22 open to the world"?** Both can tell you. Config checks the **rule** in the security group; Inspector checks whether the port is really **reachable** through the whole network path.

---

## 11. 📝 Cheat sheet

- Finds known holes (CVEs) in EC2, ECR and Lambda, plus reachable ports. Does not patch, does not block.
- EC2: agent (SSM), agentless (snapshot) or **hybrid**. ECR: enhanced, continuous or on push. Lambda: `$LATEST`, used in the last 90 days.
- Fix order: exploit + fix + running, then EPSS, then score.
- 15 days free. Mumbai: $0.0021/h EC2, $0.0005/h Lambda, $0.11/push, $0.01/re-scan, $0.03/CI scan.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next:** [Amazon GuardDuty](../02-amazon-guardduty/notes.md). The lock was weak for 20 days. Now see how the watchman noticed the intruder.
