# 4.1 Amazon S3 (Simple Storage Service): ShopFast's unlimited warehouse

| | |
|---|---|
| **Level** | Beginner → Intermediate → Advanced (each concept file labels its parts 🟢 🟡 🔴) |
| **Prerequisites** | IAM basics (users, roles, policies); AWS CLI v2 signed in with `aws configure sso`; Python 3 with `pip install boto3` for some helpers. Helpful: [2.8 VPC endpoints](../../02-vpc-networking/08-vpc-endpoints/notes.md), [11.1 KMS & ACM](../../11-security-compliance/01-data-security-acm-kms-secrets/README.md) |
| **Estimated cost** | Reading: free. Labs stay inside the **free tier** (5 GB S3 Standard, 20,000 GET, 2,000 PUT; CloudFront 1 TB + 10M requests/month; SQS 1M requests) except: 💰 optional Cross-Region Replication (~$0.086/GB transferred, a few KB in the lab) and optional request metrics (~$0.30/metric/month). **All 3 labs in one sitting: under $0.05.** |
| **Time** | 4–5 hours for the six concepts and the labs |

**🎓 Learning outcomes.** After this topic you can:

1. Explain buckets, objects, keys, prefixes, consistency, durability and S3's size and request limits, and create a production-ready bucket.
2. Choose the right **storage class** for each kind of data and write **lifecycle rules** that cut the bill without breaking apps.
3. Secure buckets with **Block Public Access**, bucket policies, **SSE-KMS + Bucket Key**, presigned URLs and access points, and audit them.
4. Recover from accidental deletes with **versioning**, design **Cross-Region Replication** for DR, and make backups undeletable with **Object Lock**.
5. Host a React frontend on a **private** bucket behind **CloudFront + OAC** with safe deploys.
6. Design keys for high request rates, trigger processing with **S3 events / EventBridge**, and monitor buckets.
7. Answer SAA-C03 / DOP-C02 scenario questions on S3.

> ⚠️ **What was tested.** Every script and Terraform file here was checked **offline only**: `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0), `shellcheck`, and Python helpers against sample data (`selftest` / `--sample`). **Nothing was run against a live AWS account.** Read each script before you run it.
>
> 💲 **Prices** are for Mumbai (`ap-south-1`), taken from the AWS Price List API in December 2026. Check the [S3 pricing page](https://aws.amazon.com/s3/pricing/) before quoting them.

---

## 🎯 Why this topic matters

> **One bad month at ShopFast.**
> **Week 1:** a cleanup script ran `aws s3 rm --recursive` on **prod** instead of dev. 41,000 product images gone. Versioning was off.
> **Week 2:** invoices were shared with an auditor by making the bucket **public** "for an hour". It stayed public for 11 days.
> **Week 3:** the S3 bill hit **$9,800**. 72 % was old logs sitting in S3 Standard.
> **Week 4:** at the 9 PM sale, uploads returned **503 SlowDown** and new products had no images for 40 minutes.
> Same root cause every time: S3 was used as "just a folder in the cloud". This topic teaches how a senior engineer runs it.

## 🧠 The big analogy: an unlimited warehouse with labelled boxes

| Warehouse | S3 | Concept |
|---|---|---|
| 🏭 The warehouse with your name on the gate, in one city | **Bucket** (one Region) | [4.1.1](01-s3-fundamentals/notes.md) |
| 📦 A labelled box (`images/products/1042/front.webp`) | **Object** + **key** | [4.1.1](01-s3-fundamentals/notes.md) |
| 🧊 Front shelves, back room, basement vault, mountain archive | **Storage classes** + **lifecycle** | [4.1.2](02-storage-classes-lifecycle/notes.md) |
| 🛂 ID badges, the gate rules board, head office's master lock, one-time gate passes | **IAM**, **bucket policy**, **Block Public Access**, **presigned URLs** | [4.1.3](03-security-encryption/notes.md) |
| ↩️ Old boxes kept on a back shelf · 🏙️ a second warehouse in another city · 🔒 a time-locked vault | **Versioning**, **replication**, **Object Lock** | [4.1.4](04-versioning-replication/notes.md) |
| 🏬 Branch stores near every customer, only the brand's trucks may enter the warehouse | **CloudFront + OAC** | [4.1.5](05-static-website-cloudfront/notes.md) |
| 🔔 More aisles = more crews · a doorbell when a box arrives · the control room | **Prefixes**, **event notifications**, **EventBridge**, **monitoring** | [4.1.6](06-performance-events-monitoring/notes.md) |

## 🗺️ Where S3 sits in ShopFast

```mermaid
flowchart LR
  U["10M customers"] --> CF["CloudFront<br/>shopfast.com"]
  CF -->|OAC| WEB[("shopfast-prod-web<br/>React build · Standard")]
  CF -->|OAC| IMG[("shopfast-prod-images<br/>Intelligent-Tiering · versioned")]
  SELL["Seller app"] -->|presigned PUT| IMG
  IMG -->|"ObjectCreated → SQS"| RES["Lambda resizer"]
  API["orders-api (ECS)<br/>gateway VPC endpoint"] -->|"PutObject SSE-KMS"| INV[("shopfast-prod-invoices<br/>KMS + Bucket Key · TLS only")]
  ALB["ALB / CloudFront / VPC Flow Logs"] --> LOG[("shopfast-prod-logs<br/>lifecycle → Deep Archive → delete 7 y")]
  IMG -->|CRR| DR[("Singapore replicas")]
  INV -->|"SRR cross-account"| VAULT[("backup account<br/>Object Lock")]
```

| Bucket | Data | Class / lifecycle | Security | Protection |
|---|---|---|---|---|
| `shopfast-prod-web` | React build | Standard | Private + OAC | Versioning (rollback) |
| `shopfast-prod-images` | Product photos | Intelligent-Tiering | Private + OAC, presigned uploads | Versioning, CRR to Singapore |
| `shopfast-prod-invoices` | PDFs with PII | Standard → IA (30 d) → Glacier IR (365 d) | SSE-KMS (CMK) + Bucket Key, strict policy, access point | Versioning, replica in backup account with Object Lock |
| `shopfast-prod-logs` | ALB, CloudFront, Flow Logs | IA → Glacier IR → Deep Archive → delete at 7 y | Write-only for log services | Object Lock (audit) |
| `shopfast-prod-backups` | Aurora exports | Glacier IR | KMS | Object Lock compliance 35 d |

## ⚖️ S3 vs the other AWS storage services

| | **S3** | **EBS** | **EFS** | **FSx** | **S3 Express One Zone** |
|---|---|---|---|---|---|
| Type | Object (API) | Block disk | Shared NFS file system | Managed Windows/Lustre/NetApp/OpenZFS | Object, one AZ |
| Attached to | Anything over HTTPS | One EC2 instance (one AZ) | Many EC2/ECS/Lambda | Many servers | Compute in the same AZ |
| Size | Unlimited (objects ≤ 50 TB) | Up to 64 TiB/volume | Petabytes, elastic | Depends | Unlimited |
| ShopFast use | Images, web, invoices, logs, backups | Boot disks, self-managed DB | Legacy CMS shared uploads | Windows file share for finance | ML feature data |
| Mumbai price (approx.) | $0.025/GB-month | gp3 ~$0.091/GB-month | ~$0.33/GB-month (Standard) | varies | $0.124/GB-month |

## 📚 Reading path (one concept per folder)

| Step | Concept | What you learn | Code |
|---|---|---|---|
| 1 | [01-s3-fundamentals](01-s3-fundamentals/notes.md) | Buckets, objects, keys, global vs **account regional namespace** (2026), 50 TB objects, multipart, consistency, defaults, bucket types | Terraform baseline bucket + `s3-basics-lab.sh` + `multipart_calc.py` |
| 2 | [02-storage-classes-lifecycle](02-storage-classes-lifecycle/notes.md) | 7 storage classes with Mumbai prices, minimum duration/size traps, lifecycle rules, Intelligent-Tiering (now a possible **default class**), restores | Terraform lifecycle + `lifecycle.json`, `lifecycle-lab.sh`, `s3_cost_calc.py` |
| 3 | [03-security-encryption](03-security-encryption/notes.md) | How S3 decides allow/deny, Block Public Access, bucket policies, SSE-S3/KMS/DSSE/C (SSE-C blocked by default since April 2026), presigned URLs, access points, audits | Terraform invoices bucket + access point, `security-lab.sh`, `presign_demo.py`, `s3_public_audit.py` |
| 4 | [04-versioning-replication](04-versioning-replication/notes.md) | Versioning and delete markers, CRR/SRR, RTC, Batch Replication, Object Lock, ransomware defence | Terraform CRR Mumbai → Singapore + Object Lock vault, `versioning-lab.sh`, `undelete.py`, `replication-lab.sh` |
| 5 | [05-static-website-cloudfront](05-static-website-cloudfront/notes.md) | Website endpoint vs CloudFront + OAC, cache headers, safe deploys, SPA routing, HTTPS with ACM | Terraform private site + distribution, `website-lab.sh`, `deploy-site.sh`, `cache_headers.py` |
| 6 | [06-performance-events-monitoring](06-performance-events-monitoring/notes.md) | Prefix request rates (11,000 GET/s since Nov 2026), multipart, Transfer Acceleration, event notifications vs EventBridge, CloudWatch, Storage Lens, logs | Terraform S3 → SQS/EventBridge + alarms, `events-lab.sh`, `prefix_spread.py` |
| 7 | [labs.md](labs.md) → [solutions.md](solutions.md) | Easy (first bucket + lifecycle), Medium (lock the gate, undo a disaster), Real-world (private website on CloudFront + upload events) | |
| 8 | [cheatsheet.md](cheatsheet.md) | One-page revision | |

## 📁 Folder map

```
01-amazon-s3/
├── README.md                          # this file
├── 01-s3-fundamentals/                # notes.md + code/terraform (baseline bucket) + code/cli (lab, cleanup, multipart_calc.py)
├── 02-storage-classes-lifecycle/      # notes.md + code/terraform (lifecycle, IT) + code/cli (lifecycle.json, lab, s3_cost_calc.py)
├── 03-security-encryption/            # notes.md + code/terraform (invoices bucket, access point) + code/cli (lab, policies, presign, audit)
├── 04-versioning-replication/         # notes.md + code/terraform (CRR + Object Lock) + code/cli (versioning, undelete, replication)
├── 05-static-website-cloudfront/      # notes.md + code/terraform (S3 + CloudFront + OAC) + code/cli (site/, lab, deploy, cache headers)
├── 06-performance-events-monitoring/  # notes.md + code/terraform (S3 → SQS/EventBridge + alarms) + code/cli (events lab, prefix_spread.py)
├── labs.md  solutions.md  cheatsheet.md
└── linkedin-post.md  linkedin-image.svg  linkedin-image.png   # in the lesson zip only
```

**Shared lab state:** `01-s3-fundamentals/code/cli/s3-basics-lab.sh` creates one lab bucket (tag `Project=shopfast-lab41`) and saves its name in `01-s3-fundamentals/code/cli/.lab41.env`. The other labs reuse it. Clean up in reverse order: events → website → replication → `01-s3-fundamentals/code/cli/cleanup.sh`.

---

**Next topic:** Module 05 Databases: RDS/Aurora, DynamoDB, ElastiCache (planned). ShopFast's orders live in Aurora and its carts in DynamoDB; Aurora exports and DynamoDB backups land in the S3 buckets you just secured, and the invoice PDFs you stored here are generated from those orders.
