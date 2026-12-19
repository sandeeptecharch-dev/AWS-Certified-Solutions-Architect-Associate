# 11.1 AWS Data Security: ACM, KMS & Secrets Manager (lock ShopFast's data in transit, at rest and in code)

| | |
|---|---|
| **Level** | Beginner → Intermediate → Advanced (each concept file labels its parts 🟢 🟡 🔴) |
| **Prerequisites** | IAM basics (users, roles, policies); [2.2 VPC foundations](../../02-vpc-networking/02-vpc-foundations/notes.md); AWS CLI v2 signed in via `aws configure sso`; `openssl` and Python 3 for the labs |
| **Estimated cost** | Reading: free. 💰 ACM public certificates for ALB/CloudFront: **free**. KMS customer managed key: **$1/month** (billed hourly, nothing while pending deletion) + $0.03 per 10,000 requests (20,000 free/month). Secrets Manager: **$0.40 per secret/month** + $0.05 per 10,000 API calls. **All 3 labs in one 2-hour sitting: under $0.05.** |
| **Time** | 2–3 hours for the three concepts and the labs |

**🎓 Learning outcomes.** After this topic you can:

1. Put **HTTPS** on an ALB and CloudFront with a free **ACM** certificate that renews itself, and explain why imported certificates are a time bomb.
2. Explain **envelope encryption**, the three kinds of **KMS keys**, and write a **key policy** that separates key admins from key users.
3. Turn on encryption at rest for **S3, EBS, RDS/Aurora, DynamoDB and Secrets Manager** with one customer managed key, and keep KMS cost low with **S3 Bucket Keys**.
4. Move a hard-coded database password into **Secrets Manager**, read it from ECS/Lambda with an IAM role, and **rotate** it without downtime.
5. Choose between **Secrets Manager**, **SSM Parameter Store** and **KMS** for a given secret, with cost in mind.
6. Answer SAA-C03 / DOP-C02 scenario questions on encryption, certificates and secret rotation.

> ⚠️ **What was tested.** Every script and Terraform file here was checked **offline only**: `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0), `shellcheck`, and Python runs against sample data (`--sample` and `selftest` modes). **Nothing was run against a live AWS account.** Read each script before you run it.

---

## 🎯 Why this topic matters

> **One bad week at ShopFast.**
> **Monday:** a developer pushed `.env` with the Aurora password to a public GitHub fork. Bots found it in 4 minutes. The password had not changed in 2 years and was shared by 11 services.
> **Thursday:** checkout in the mobile app failed for 3 hours. `api.shopfast.com` used an **imported** certificate bought from a reseller. Nobody renewed it. ACM does not renew what it did not issue.
> Both incidents had the same root cause: **keys, passwords and certificates were managed by humans with calendars**.

This topic hands those jobs to AWS:

| Data state | Risk | AWS service | ShopFast example |
|---|---|---|---|
| **In transit** (moving over the network) | Someone reads or changes traffic | **ACM** (AWS Certificate Manager): TLS certificates | `https://shopfast.com` on CloudFront, `api.shopfast.com` on the ALB |
| **At rest** (stored on disk) | Stolen disk, snapshot or bucket | **KMS** (Key Management Service): encryption keys | Orders in Aurora, invoices in S3, carts in DynamoDB |
| **In code / config** (credentials) | Leaked password, never rotated | **Secrets Manager**: store + rotate secrets | Aurora password, Razorpay API key, JWT signing secret |

## 🧠 The big analogy: the society office's three security desks

Our VPC is a **gated housing society** (lesson 2.2). The society office runs three desks:

| Desk | AWS | One-line meaning |
|---|---|---|
| 🪪 **The ID-card office** that prints the society's official, sealed visitor passes and reprints them before they expire | **ACM** | Issues and **auto-renews** TLS certificates so browsers trust `shopfast.com` and traffic is encrypted |
| 🏦 **The bank-locker vault** where master keys never leave the vault. You hand in a box, the clerk locks or unlocks it, and the register records who asked | **KMS** | Keys live in hardware security modules (HSMs) and **never leave unencrypted**. Every use is logged in CloudTrail |
| 🗝️ **The key cabinet with a watchman** that holds spare flat keys, hands them only to badge holders, logs every hand-out and **changes the locks every 30 days** | **Secrets Manager** | Stores passwords and API keys (encrypted with KMS), gives them only to IAM roles, and **rotates** them |

## 🗺️ Where the three services sit in ShopFast

```mermaid
flowchart LR
  U["Customer browser"] -->|"HTTPS (ACM cert in us-east-1)"| CF["CloudFront<br/>shopfast.com"]
  CF -->|"HTTPS (ACM cert in ap-south-1)"| ALB["ALB<br/>api.shopfast.com"]
  subgraph VPC["shopfast-prod VPC 10.0.0.0/16 · ap-south-1"]
    ALB --> ECS["ECS task orders-api<br/>task role: read 1 secret"]
    ECS -->|"1 GetSecretValue at start"| SM["Secrets Manager<br/>prod/orders/aurora"]
    ECS -->|"TLS 5432"| DB[("Aurora PostgreSQL<br/>encrypted with CMK")]
    ECS --> S3[("S3 invoices<br/>SSE-KMS + Bucket Key")]
  end
  SM -. "decrypt" .-> KMS["KMS key<br/>alias/shopfast-data"]
  DB -. "data keys" .-> KMS
  S3 -. "data keys" .-> KMS
  KMS -. "every call" .-> CT["CloudTrail"]
```

## ⚖️ The one comparison table to remember

| | ACM | KMS | Secrets Manager |
|---|---|---|---|
| Protects | Data **in transit** (TLS) | Data **at rest** (keys for encryption) | **Credentials** (passwords, API keys, tokens) |
| What it stores | X.509 certificates + their private keys | Encryption keys (never exported in plaintext) | Secret values up to 64 KB, encrypted with KMS |
| Automatic lifecycle | **Auto-renewal** (DNS-validated, in use) | **Automatic key rotation** (90–2,560 days) | **Automatic secret rotation** (as often as every 4 hours) |
| Who uses it | ALB, CloudFront, API Gateway, App Runner… | S3, EBS, RDS, DynamoDB, Secrets Manager, Lambda… and your code | Your app (ECS, EKS, Lambda), RDS managed passwords |
| Price | Public certs on AWS services: **free** | **$1/key/month** + $0.03/10k requests | **$0.40/secret/month** + $0.05/10k calls |
| Biggest gotcha | CloudFront certs must be in **us-east-1** | The **key policy** decides everything; delete = data gone forever | Hard-coded fallbacks and no caching (cost + throttling) |

## 📚 Reading path (one concept per folder)

| Step | Concept | What you learn | Code |
|---|---|---|---|
| 1 | [01-acm](01-acm/notes.md) | TLS in 2 minutes, public vs private certs, DNS validation, 198-day validity and auto-renewal, Regions (us-east-1 for CloudFront), imported and exportable certs, ALB TLS policies, expiry alerts | Terraform (DNS-validated cert, ALB HTTPS listener, expiry alarm) + CLI (import a self-signed cert, request a public cert) + `cert_expiry_check.py` |
| 2 | [02-kms](02-kms/notes.md) | Envelope encryption, AWS owned vs AWS managed vs customer managed keys, key policies, grants, encryption context, rotation, deletion, multi-Region keys, S3 Bucket Keys, quotas | Terraform (CMK with least-privilege key policy + encrypted S3 bucket) + CLI lab + `envelope_demo.py`, `key_policy_lint.py` |
| 3 | [03-secrets-manager](03-secrets-manager/notes.md) | Secrets, versions and staging labels, rotation (managed, single-user, alternating users), resource policies, ECS/Lambda/EKS integration, caching, Secrets Manager vs Parameter Store | Terraform (secret with write-only value + least-privilege task policy) + CLI lab + `get_secret.py`, `secret_scan.py` |
| 4 | [labs.md](labs.md) → [solutions.md](solutions.md) | Easy (ACM expiry watch), Medium (KMS envelope encryption + key policy), Real-world (kill the hard-coded password) | |
| 5 | [cheatsheet.md](cheatsheet.md) | One-page revision | |

## 📁 Folder map

```
01-data-security-acm-kms-secrets/
├── README.md              # this file: story, analogy, where each service sits, comparison
├── 01-acm/                # notes.md + code/terraform (cert, validation, HTTPS listener, alarm) + code/cli
├── 02-kms/                # notes.md + code/terraform (CMK + S3 SSE-KMS) + code/cli (lab, envelope demo, policy lint)
├── 03-secrets-manager/    # notes.md + code/terraform (secret + task policy) + code/cli (lab, reader, scanner)
├── labs.md  solutions.md  cheatsheet.md
└── linkedin-post.md  linkedin-image.svg  linkedin-image.png   # in the lesson zip only
```

---

**Next topic:** [2.10 Route 53](../../02-vpc-networking/README.md) (back to the networking series). ACM's DNS validation writes CNAME records into a Route 53 hosted zone, and `shopfast.com` → CloudFront → ALB is all Route 53 alias records. You just used Route 53 to prove you own the domain; next you learn how it sends 10 million users to the right Region.
