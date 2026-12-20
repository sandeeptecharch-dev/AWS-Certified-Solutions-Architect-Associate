# 4.1.3 S3 Security & encryption: who may open the warehouse gate

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [4.1.1 S3 fundamentals](../01-s3-fundamentals/notes.md); IAM policies; [11.1 KMS](../../../11-security-compliance/01-data-security-acm-kms-secrets/02-kms/notes.md) helps but is not required |
| **Estimated cost** | Block Public Access, bucket policies, SSE-S3, presigned URLs, IAM Access Analyzer for S3: **free**. 💰 SSE-KMS: KMS request fees (cut ~99 % with a Bucket Key) + $1/month per customer managed key. Access points: free. Lab: **< $0.01** |
| **Learning outcomes** | Explain how S3 decides allow/deny (IAM + bucket policy + Block Public Access + KMS), write least-privilege bucket policies, choose between SSE-S3, SSE-KMS, DSSE-KMS and client-side encryption, share objects safely with presigned URLs and access points, and audit buckets for public exposure |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, `s3_public_audit.py --sample`, `presign_demo.py selftest`). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> A ShopFast developer needed to share 200 invoice PDFs with an auditor. They turned off **Block Public Access** on `shopfast-invoices` and added `"Principal": "*"` to the bucket policy "for one hour".
> They forgot. **Eleven days later** a security researcher emailed: "your customers' invoices (names, addresses, phone numbers) are public".
> The fix was free and existed all along: **presigned URLs** valid for 24 hours, Block Public Access locked at the **account** level, and an **SCP** so nobody can turn it off again.

---

## 2. 🧠 Simple analogy

| Warehouse | S3 security |
|---|---|
| The **company ID badge** decides which warehouses an employee may enter | **IAM policy** (identity-based): what a user/role may do |
| The **rules board at the warehouse gate**: "only the billing team, only through the main gate" | **Bucket policy** (resource-based): who may access this bucket and how |
| A **master lock** from head office that overrides any gate rule that would let the public in | **Block Public Access** (account or bucket level) |
| A **one-time gate pass** with an expiry time, signed by an employee | **Presigned URL** |
| **Separate side doors** for each team, each with its own rules board | **S3 Access Points** |
| Boxes **sealed with a tamper-proof lock**; the bank-locker vault holds the key | **Encryption at rest** (SSE-S3 / SSE-KMS) |
| Trucks with **closed, locked doors** on the road | **TLS in transit** (deny `aws:SecureTransport = false`) |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Private by default.** A new bucket can be read only by the account that owns it (and only by identities whose IAM policy allows it).
- **Block Public Access (BPA):** 4 switches, at **account** level and **bucket** level. **On by default** for new buckets (since April 2023). Keep all 4 on everywhere unless the bucket truly hosts public content, and even then prefer CloudFront ([4.1.5](../05-static-website-cloudfront/notes.md)).
  - `BlockPublicAcls`, `IgnorePublicAcls`: stop public ACLs (Access Control Lists).
  - `BlockPublicPolicy`, `RestrictPublicBuckets`: stop public bucket policies.
- **Object Ownership = Bucket owner enforced:** ACLs are **disabled**. The bucket owner owns every object, even ones uploaded by other accounts. Default since April 2023. Use policies, never ACLs.
- **Encryption at rest is always on.** Since January 2023 every new object is encrypted with at least **SSE-S3**.
- **IAM policy example** (the `orders-api` ECS task role may write invoices, nothing else):

```json
{
  "Effect": "Allow",
  "Action": ["s3:PutObject"],
  "Resource": "arn:aws:s3:::shopfast-prod-invoices-<YOUR_ACCOUNT_ID>-ap-south-1/invoices/*"
}
```

### 🟡 Intermediate

- **How S3 decides (same account):** request is allowed if **IAM policy OR bucket policy** allows it, and **nothing denies** it. An explicit `Deny` anywhere wins. BPA and SCPs (Service Control Policies) can still block.
- **Cross-account:** **both** sides must allow: the other account's IAM policy **and** your bucket policy (or an access point policy).
- **Bucket policy patterns ShopFast uses:**

| Statement | Condition | Purpose |
|---|---|---|
| Deny `s3:*` | `aws:SecureTransport = false` | **TLS only** |
| Deny `s3:PutObject` | `s3:x-amz-server-side-encryption-aws-kms-key-id` ≠ our key | Only **our** KMS key |
| Deny `s3:*` except listed roles | `aws:PrincipalArn` not in list | "Only these 3 roles, ever" |
| Deny | `aws:SourceVpce` ≠ `vpce-…` | Only from our **VPC endpoint** (lesson 2.8) |
| Allow `s3:GetObject` to CloudFront | `AWS:SourceArn = distribution ARN` | **OAC** ([4.1.5](../05-static-website-cloudfront/notes.md)) |

- **Encryption options:**

| Option | Who holds the key | Audit trail of key use | Cost | Use for |
|---|---|---|---|---|
| **SSE-S3** (AES-256) | S3 | No | Free | Default; public images, website files |
| **SSE-KMS** (AWS managed `aws/s3`) | KMS, AWS-managed key | Yes (CloudTrail) | KMS requests | Quick audit, single account |
| **SSE-KMS** (customer managed key) | KMS, **your** key policy | Yes | $1/key/month + requests (use **Bucket Key**) | Invoices, PII, cross-account control |
| **DSSE-KMS** (dual-layer) | KMS, two layers of encryption | Yes | Higher | Regulated workloads that require two layers |
| **SSE-C** (you send the key on every request) | You | No | Free | Legacy only. **Blocked by default on new buckets since April 2026** |
| **Client-side** (encrypt before upload) | You (often KMS + Encryption SDK) | Your app | Your effort | Data S3 must never see in plaintext |

- **S3 Bucket Key:** S3 gets one data key from KMS per bucket for a while and derives object keys from it. Cuts KMS calls and cost **up to 99 %**. Turn it on with every SSE-KMS bucket.
- **Presigned URL:** a URL signed with **your** credentials that lets anyone holding it do **one action** (GET or PUT) on **one key** until it expires.
  - Max **7 days** with long-term IAM user keys (SigV4). With a role's temporary credentials, it dies when the **session** expires (e.g. 1 hour for an ECS task role session, often less).
  - The signer must have permission at **use time**. Remove the permission → the URL stops working.
  - ShopFast: sellers upload product photos **directly to S3** with a presigned PUT; the API never touches the bytes.

### 🔴 Advanced

- **S3 Access Points:** named endpoints on one bucket, each with its own policy (and optionally **VPC-only**). Instead of one 400-line bucket policy, `analytics-ap` (read `logs/`), `finance-ap` (read `invoices/`). Up to 10,000 per account per Region.
- **Multi-Region Access Points:** one global endpoint that routes to the nearest replica bucket (pairs with CRR, [4.1.4](../04-versioning-replication/notes.md)).
- **S3 Access Grants:** map corporate directory users/groups (IAM Identity Center) to S3 prefixes, for data lakes with many human users.
- **IAM Access Analyzer for S3:** lists buckets shared publicly or with other accounts. Free. Check it weekly (or alert via Security Hub).
- **Amazon Macie:** scans buckets for PII (credit card numbers, Aadhaar-like IDs, phone numbers). 💰 per GB scanned.
- **Condition keys to know:** `aws:SecureTransport`, `aws:SourceVpce`, `aws:SourceIp`, `aws:PrincipalOrgID` (only my AWS Organization), `s3:x-amz-server-side-encryption`, `s3:x-amz-server-side-encryption-aws-kms-key-id`, `s3:ResourceAccount`, `s3:signatureAge`, `s3:x-amz-bucket-namespace` (require the account regional namespace).
- **Data perimeter:** SCP + VPC endpoint policy + bucket policy together ensure "only my identities, only my buckets, only from my networks".
- **Object Lambda** and **Object Lock** are related tools: Lock is covered in [4.1.4](../04-versioning-replication/notes.md).

---

## 4. 🗺️ Architecture diagram

### 4a. Every request passes 5 checks

```mermaid
flowchart TD
  R["Request: GetObject invoices/inv-1042.pdf"] --> A{"Block Public Access<br/>blocks this?"}
  A -->|yes| D1["❌ Denied"]
  A -->|no| B{"Explicit Deny in SCP,<br/>IAM, bucket policy,<br/>VPC endpoint policy?"}
  B -->|yes| D2["❌ Denied"]
  B -->|no| C{"Allow in IAM policy<br/>or bucket policy?<br/>(both if cross-account)"}
  C -->|no| D3["❌ Denied (implicit)"]
  C -->|yes| K{"SSE-KMS object:<br/>caller allowed kms:Decrypt?"}
  K -->|no| D4["❌ AccessDenied (KMS)"]
  K -->|yes| OK["✅ Object returned over TLS"]
```

### 4b. Seller photo upload with a presigned PUT

```
 Seller app ──(1) "I want to upload front.jpg"──► catalog-api (ECS, role: s3:PutObject on images/uploads/*)
     ▲                                                │ (2) generate presigned PUT, 5 minutes, exact key + content type
     └────────────(3) URL ◄───────────────────────────┘
 Seller app ──(4) HTTP PUT front.jpg (bytes go straight to S3, not through the API) ──► S3 shopfast-images
                                                                                        └─ (5) event → resize Lambda (4.1.6)
```

---

## 5. ⚖️ When to use / when NOT to use

| Need | Use | Not |
|---|---|---|
| App on AWS reads/writes its own bucket | **IAM role** policy | Access keys in config files |
| Other AWS account (auditor, partner) reads a prefix | **Bucket policy** or **access point** + their IAM | Making the bucket public |
| One customer downloads their invoice | **Presigned GET** (minutes) | Public object, long-lived link |
| Browser/mobile uploads big files | **Presigned PUT** or POST policy | Streaming bytes through your API |
| Public website/images | **CloudFront + OAC**, bucket private | Public bucket / website endpoint |
| Many teams, many prefixes, policy too big (20 KB limit) | **Access points** | One giant bucket policy |
| Thousands of employees from the corporate directory | **S3 Access Grants** | Hand-written IAM users |
| Audit who read PII | **SSE-KMS (CMK)** + CloudTrail data events | SSE-S3 only |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **S3 → Block Public Access settings for this account →** all 4 on. (Do this once per account.)
2. Bucket → **Permissions → Bucket policy →** paste [code/cli/tls-only-policy.json](code/cli/tls-only-policy.json) with your bucket name.
3. Bucket → **Properties → Default encryption →** SSE-KMS, your key, **Bucket Key: Enable**.
4. Open an object → **Object actions → Share with a presigned URL →** 10 minutes. Open it in a private browser window. Wait 10 minutes. Try again.
5. **IAM → Access Analyzer → Analyzers** (or S3 → **Access analyzer for S3**): check for public or cross-account buckets.

### 6b. AWS CLI 🟡

```bash
# Lock public access for the whole account (one time)
aws s3control put-public-access-block --account-id <YOUR_ACCOUNT_ID> \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
# Expected: no output

# Attach the TLS-only bucket policy (replace BUCKET_NAME inside the file first)
aws s3api put-bucket-policy --bucket <BUCKET> --policy file://tls-only-policy.json
# Expected: no output

# Is the bucket public? (S3 evaluates the policy for you)
aws s3api get-bucket-policy-status --bucket <BUCKET> --query PolicyStatus.IsPublic
# Expected: false

# Switch default encryption to SSE-KMS with a Bucket Key
aws s3api put-bucket-encryption --bucket <BUCKET> --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"aws:kms","KMSMasterKeyID":"alias/shopfast-data"},"BucketKeyEnabled":true}]}'
# Expected: no output

# Presigned GET for one invoice, valid 15 minutes
aws s3 presign s3://<BUCKET>/invoices/2026/12/invoice-1042.pdf --expires-in 900
# Expected: https://<BUCKET>.s3.ap-south-1.amazonaws.com/invoices/...&X-Amz-Expires=900&X-Amz-Signature=...

# Prove the TLS-only policy works: the SAME signed URL over https works, over http is refused
URL=$(aws s3 presign s3://<BUCKET>/invoices/2026/12/invoice-1042.pdf --expires-in 300)
curl -s -o /dev/null -w '%{http_code}\n' "$URL"; curl -s -o /dev/null -w '%{http_code}\n' "${URL/https:/http:}"
# Expected: 200, then 403
```

Files: [code/cli/security-lab.sh](code/cli/security-lab.sh), [code/cli/tls-only-policy.json](code/cli/tls-only-policy.json), [code/cli/bad-public-policy.json](code/cli/bad-public-policy.json). Helpers: [code/cli/presign_demo.py](code/cli/presign_demo.py) (presigned GET and PUT with boto3; `selftest` runs offline), [code/cli/s3_public_audit.py](code/cli/s3_public_audit.py) (checks every bucket for BPA, ACLs, encryption, TLS-only and public policies; `--sample` runs offline).

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) builds the invoices bucket ShopFast runs in production: SSE-KMS with Bucket Key, a bucket policy that denies non-TLS, denies uploads with the wrong key, and allows only listed roles; plus an **access point** for the finance team limited to `invoices/`.

```hcl
statement {
  sid     = "DenyWrongKmsKey"
  effect  = "Deny"
  actions = ["s3:PutObject"]
  resources = ["${aws_s3_bucket.invoices.arn}/*"]
  principals {
    type        = "*"
    identifiers = ["*"]
  }
  condition {
    test     = "StringNotEqualsIfExists"
    variable = "s3:x-amz-server-side-encryption-aws-kms-key-id"
    values   = [var.kms_key_arn]
  }
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- **Account-level BPA on** in every account + SCP denying `s3:PutAccountPublicAccessBlock` and `s3:PutBucketPublicAccessBlock` except for the security role.
- **Roles, not users.** No IAM user access keys for apps. Presigned URLs are signed by roles (short sessions = short URLs).
- Invoices & PII: **SSE-KMS with a CMK** + Bucket Key, deny wrong key, deny non-TLS, `aws:PrincipalOrgID` guard.
- Private subnets reach S3 via the **gateway VPC endpoint** (free, lesson 2.8). Bucket policy can require `aws:SourceVpce`.

### 📈 Scalability & HA
- Presigned uploads remove the API from the data path: the API handles 1 small request, S3 handles the 20 MB upload.
- Access points scale policy management across teams without hitting the **20 KB bucket policy size limit**.
- SSE-KMS at high request rates can hit KMS **request quotas** → Bucket Key.

### 👀 Monitoring & alerts
- **Security Hub** controls S3.1 (account BPA), S3.2/S3.3 (no public read/write), S3.5 (TLS only), S3.8 (bucket BPA).
- EventBridge on CloudTrail: `PutBucketPolicy`, `DeleteBucketPolicy`, `PutBucketPublicAccessBlock`, `DeletePublicAccessBlock` → SNS to security within a minute.
- **IAM Access Analyzer** findings for external access; **Macie** for PII discovery on invoices.
- Run [s3_public_audit.py](code/cli/s3_public_audit.py) in CI for every account.

### 💰 Cost
- BPA, policies, SSE-S3, presigned URLs, access points, Access Analyzer for S3: **$0**.
- SSE-KMS without Bucket Key on a busy bucket: 100 million object reads × $0.03/10,000 = **$300/month** in KMS. With Bucket Key: **a few dollars**.
- CloudTrail **data events** for S3 cost $0.10 per 100,000 events: enable on sensitive buckets only (invoices), not on images.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Turning off BPA "for a quick share" | Public data leak | Presigned URL; account-level BPA + SCP |
| Using ACLs for cross-account uploads | Objects owned by the uploader, you can't read them | Bucket owner enforced (ACLs off) + bucket policy |
| SSE-KMS bucket, role has `s3:GetObject` but no `kms:Decrypt` | `AccessDenied` that "makes no sense" | Grant `kms:Decrypt` (key policy + IAM) |
| Presigned URL signed by a role with a 1-hour session, set to 7 days | URL dies after 1 hour | Expect session-bound expiry; use CloudFront signed URLs for long links |
| `"Resource": "arn:aws:s3:::bucket"` for `GetObject` | Denied (objects need `/*`) | Bucket ARN for `ListBucket`, `bucket/*` for objects |
| `Principal: "*"` with `aws:SourceIp` for "office only" | Breaks behind NAT/VPN; easy to get wrong | VPC endpoint + `aws:SourceVpce`, or IAM Identity Center |
| Public bucket for website images | Anyone can hotlink and bill you for data out | CloudFront + OAC, bucket private |

---

## 9. 🧪 Practice lab

[Lab 2 (Medium)](../labs.md#-lab-2-medium-lock-the-gate-then-undo-a-disaster) adds the TLS-only policy, proves HTTP is refused, creates presigned GET and PUT URLs and watches them expire, tries to attach a public policy (BPA blocks it), and runs `s3_public_audit.py`. Then it moves to versioning in [4.1.4](../04-versioning-replication/notes.md). Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **An auditor in another AWS account must read `invoices/2026/` for 2 weeks. How?** Bucket policy (or an access point policy) allowing the auditor's **role ARN** `s3:GetObject` on that prefix + `kms:Decrypt` in the KMS key policy; their IAM must allow it too. Remove after 2 weeks. Never public.
2. **A role has `s3:GetObject` on the bucket but gets `AccessDenied` on some objects. What do you check?** Whether those objects are **SSE-KMS** and the role lacks `kms:Decrypt`; also any explicit Deny (bucket policy, SCP, VPC endpoint policy).
3. **Mobile users must upload 50 MB videos without going through your API servers. Design?** API issues a **presigned PUT** (or presigned multipart) URL; the app uploads straight to S3; an S3 event triggers processing.
4. **The company must prove every invoice read is logged and keys are controlled by the company. Encryption choice?** **SSE-KMS with a customer managed key** + CloudTrail (data events for S3, KMS events for Decrypt).
5. **How do you guarantee no bucket in any account can ever become public?** Account-level **Block Public Access** in every account + **SCP** that denies changing it; monitor with Security Hub / Access Analyzer.

---

## 11. 📝 Cheat sheet

- Private by default · BPA on (account + bucket) · ACLs off (bucket owner enforced) · SSE-S3 always on · SSE-C blocked on new buckets (Apr 2026).
- Allow = IAM **or** bucket policy (same account); IAM **and** bucket policy (cross-account); **explicit Deny wins**; KMS needs its own allow.
- Bucket policy musts: deny non-TLS, deny wrong KMS key, OAC for CloudFront.
- Presigned URL: one key, one action, max 7 days (IAM user) or the role session.
- Bucket Key = ~99 % fewer KMS calls.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [4.1.4 Versioning, replication & Object Lock](../04-versioning-replication/notes.md): undo button, second warehouse, and a vault nobody can empty.
