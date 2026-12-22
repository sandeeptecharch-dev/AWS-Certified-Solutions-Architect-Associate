# 4.1 Amazon S3: Cheat sheet

| | |
|---|---|
| **Level** | Revision (all levels) |
| **Prerequisites** | The six concept notes |
| **Estimated cost** | Reading: free |
| **Learning outcomes** | Recall S3 limits, classes, security rules, commands and prices in 5 minutes before an interview or exam |

> 🧠 **S3 = an unlimited warehouse with labelled boxes.** Bucket = warehouse (one Region) · object = box · key = label · storage class = shelf · bucket policy = gate rules · BPA = head office's master lock · presigned URL = one-time gate pass · versioning = old boxes kept · CRR = second warehouse · Object Lock = time-locked vault · CloudFront = branch stores · events = doorbell.

## 📏 Limits & facts

| Item | Value |
|---|---|
| Object size | 0 B – **50 TB** (48.8 TiB; was 5 TB until Dec 2025) |
| Single PUT | **5 GB** max · multipart recommended > **100 MB** |
| Multipart | **10,000** parts · 5 MiB – 5 GiB each · CLI default part 8 MB |
| Request rate per prefix | **3,500** PUT/COPY/POST/DELETE · **11,000** GET/HEAD per second (Nov 2026) |
| Consistency | **Strong** read-after-write for everything (incl. LIST) |
| Durability / availability | 11 nines · Standard 99.99 % design, ≥ 3 AZs |
| Buckets per account | 10,000 default (up to 1 million) |
| Bucket names | 3–63 chars, lowercase; global namespace, or **account regional** `-<acct>-<region>-an` (Mar 2026) |
| Bucket policy size | 20 KB |
| Metadata | user metadata 2 KB · 10 tags per object |
| Lifecycle rules | 1,000 per bucket, run daily |

## 🧊 Storage classes (Mumbai, $/GB-month)

| Class | Price | Min days | Min size | Retrieval | Notes |
|---|---|---|---|---|---|
| Standard | 0.025 | – | – | – | Default; hot data |
| Intelligent-Tiering | 0.025 → 0.0138 → 0.005 | – | < 128 KB not monitored | free | +$0.0025/1k objects; can be bucket default (Nov 2026) |
| Standard-IA | 0.0138 | 30 | 128 KB | $0.01/GB | Infrequent, instant |
| One Zone-IA | 0.011 | 30 | 128 KB | $0.01/GB | **1 AZ**, re-creatable data |
| Glacier Instant Retrieval | 0.005 | 90 | 128 KB | $0.03/GB | ms access, quarterly reads |
| Glacier Flexible Retrieval | 0.0045 | 90 | – | min–hours | Expedited 1–5 min · Standard 3–5 h · Bulk 5–12 h |
| Glacier Deep Archive | ~0.002 | 180 | – | 12–48 h | Audit, compliance |
| Express One Zone | 0.124 | – | – | – | Directory bucket, 1 AZ, single-digit ms |

## 🔐 Security rules

- New buckets: **BPA on**, **ACLs off** (BucketOwnerEnforced), **SSE-S3 on**, **SSE-C blocked** (Apr 2026).
- Allow = IAM **or** bucket policy (same account) · IAM **and** bucket policy (cross-account) · **explicit Deny wins** · SSE-KMS also needs `kms:Decrypt`.
- Bucket policy musts: deny `aws:SecureTransport=false` · deny wrong KMS key · OAC for CloudFront (`AWS:SourceArn`).
- Encryption: SSE-S3 (free) · **SSE-KMS + Bucket Key** (audit, ~99 % fewer KMS calls) · DSSE-KMS (2 layers) · client-side.
- Presigned URL: one key + one action, ≤ 7 days, dies with the signer's session.
- Access points for teams · Access Grants for directory users · Access Analyzer + Macie for audits.

## ↩️ Versioning, replication, Object Lock

- Versioning: Unversioned → Enabled ↔ Suspended. Delete = **delete marker**. Every version billed → `NoncurrentVersionExpiration`.
- CRR/SRR: versioning on both, IAM role, **new objects only** (Batch Replication for old), permanent deletes never replicate, delete markers optional, RTC = **15 min / 99.99 %** (+$0.015/GB).
- Object Lock: **governance** (bypass permission) · **compliance** (nobody, not even root) · legal hold (no date).
- Mumbai → Singapore transfer: **$0.086/GB**.

## 🏬 Website & CloudFront

- Production: **private bucket (REST endpoint) + CloudFront + OAC + ACM (us-east-1) + WAF**. Website endpoint = HTTP only + public bucket.
- Hashed assets `max-age=31536000, immutable` · `index.html` `no-cache` · deploy assets → index → invalidate `/index.html`.
- SPA: 403/404 → `/index.html` (200). Free tier: **1 TB + 10M requests/month**, 1,000 invalidation paths/month.

## 🔔 Events & monitoring

- Notifications: SQS (standard) / SNS / Lambda, prefix + suffix filters, at-least-once, free. **EventBridge**: all events, rich filters, many targets, replay, $1/M.
- Never write output into the trigger prefix (loop).
- CloudWatch storage metrics (daily, free) · request metrics (1 min, paid) · access logs · CloudTrail data events ($0.10/100k) · Storage Lens · Inventory.

## 💰 Mumbai prices to remember

| Item | Price |
|---|---|
| Standard storage | $0.025/GB-month (first 50 TB) |
| PUT/COPY/POST/LIST | $0.005 per 1,000 |
| GET | $0.0004 per 1,000 |
| Data out to internet | $0.1093/GB after 100 GB free (use CloudFront: S3 → CloudFront is free) |
| Lifecycle transitions | $0.01 /1k (IA) · $0.02 /1k (Glacier IR) · $0.07 /1k (Deep Archive) |

## 💻 Top CLI commands

```bash
aws s3api create-bucket --bucket <B> --region ap-south-1 --create-bucket-configuration LocationConstraint=ap-south-1
aws s3 cp file s3://<B>/key --storage-class INTELLIGENT_TIERING --content-type image/webp
aws s3 sync dist/ s3://<B>/ --delete --cache-control "public, max-age=31536000, immutable"
aws s3api head-object --bucket <B> --key <K>
aws s3api list-object-versions --bucket <B> --prefix <P>
aws s3api put-bucket-lifecycle-configuration --bucket <B> --lifecycle-configuration file://lifecycle.json
aws s3api put-public-access-block --bucket <B> --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws s3api get-bucket-policy-status --bucket <B>
aws s3 presign s3://<B>/<K> --expires-in 900
aws s3api restore-object --bucket <B> --key <K> --restore-request '{"Days":3,"GlacierJobParameters":{"Tier":"Bulk"}}'
aws s3api list-multipart-uploads --bucket <B>
aws cloudfront create-invalidation --distribution-id <ID> --paths /index.html
```

## ✅ Senior-engineer checklist for every bucket

1. Name with account + Region · tags (Project, Environment, Owner, DataClass).
2. BPA on · ACLs off · TLS-only policy · least-privilege roles (no access keys).
3. Encryption: SSE-S3, or SSE-KMS + Bucket Key for sensitive data.
4. Versioning on (prod) + noncurrent expiration + abort-multipart rule.
5. Storage class / lifecycle matched to access pattern.
6. Replication or Object Lock where the data matters.
7. Events instead of polling; key spread for hot workloads.
8. Monitoring: storage metrics alarms, Storage Lens, CloudTrail data events for PII.

---

Back to: [README.md](README.md) · [labs.md](labs.md) · [solutions.md](solutions.md)
