# 4.1.1 S3 Fundamentals: buckets, objects and keys (ShopFast's unlimited warehouse)

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [Topic README](../README.md); AWS CLI v2 signed in with `aws configure sso`; IAM basics (roles, policies) |
| **Estimated cost** | Free tier (first 12 months / free plan credits): 5 GB Standard storage, 20,000 GET, 2,000 PUT. After that in Mumbai (`ap-south-1`): 💰 **$0.025/GB-month** Standard, **$0.005 per 1,000 PUT/LIST**, **$0.0004 per 1,000 GET**. Lab: **< $0.01** |
| **Learning outcomes** | Explain buckets, objects, keys, prefixes and metadata; name buckets safely (global vs account regional namespace); upload small and large files (multipart); know S3's consistency, durability and size limits; create a production-ready bucket baseline in CLI and Terraform |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, `multipart_calc.py selftest`). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> ShopFast's first product-image store was a 2 TB EBS disk on one EC2 instance. On launch day the disk filled up at 9 PM.
> New sellers could not upload photos for 3 hours. The instance then died with the disk attached. Restoring took a day.
> Moving images to **Amazon S3** (Simple Storage Service) removed the disk, the size limit and the single point of failure in one change.

---

## 2. 🧠 Simple analogy

**S3 = an unlimited warehouse with labelled boxes.**

| Warehouse | S3 |
|---|---|
| The warehouse building, with your company's name on the gate | **Bucket** (a container with a unique name, in one Region) |
| A box on a shelf | **Object** (your file + its metadata), up to **50 TB** |
| The label on the box: `images/products/1042/front.jpg` | **Key** (the object's full name) |
| Aisle signs like "images/products/" | **Prefix** (part of the key; there are no real folders) |
| The packing slip stuck on the box | **Metadata** (Content-Type, Cache-Control, your own `x-amz-meta-*`) |
| The warehouse copies every box to 3 buildings across town | S3 Standard stores data across **≥ 3 Availability Zones** |
| You never run out of shelf space | **No capacity planning**: pay only for what you store |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Object storage:** you store whole files (objects) and read or replace them whole. Not a disk (that's **EBS**, Elastic Block Store). Not a shared file system (that's **EFS**, Elastic File System).
- **Bucket:** lives in **one Region** (we use `ap-south-1`, Mumbai). Data never leaves that Region unless you copy or replicate it.
- **Bucket names:** 3–63 characters, lowercase letters, numbers, dots and hyphens.
  - Classic **global namespace**: the name must be unique across **all AWS accounts in the world**. `shopfast` is probably taken.
  - New (March 2026) **account regional namespace**: names end with `-<account-id>-<region>-an`, e.g. `shopfast-images-<YOUR_ACCOUNT_ID>-ap-south-1-an`. Only your account can use that suffix, so no name squatting.
- **Object:** data + metadata + key. Size **0 bytes to 50 TB** (AWS decimal TB = 48.8 TiB = 10,000 parts × 5 GiB; raised from 5 TB in December 2025).
- **Key:** the full name, e.g. `images/products/1042/front.jpg`. The "folders" in the console are just a display of `/` in keys.
- **URL style:** `https://<bucket>.s3.ap-south-1.amazonaws.com/<key>` (virtual-hosted style; the older path style is legacy).
- **Durability:** designed for **99.999999999 %** ("11 nines"). Store 10 million objects and expect to lose one every 10,000 years.
- **Availability:** S3 Standard is designed for 99.99 % (SLA 99.9 %).
- **Defaults on every new bucket today:** Block Public Access **on**, ACLs **disabled** (Object Ownership = bucket owner enforced), encryption **SSE-S3 on**, SSE-C **blocked** (since April 2026).

### 🟡 Intermediate

- **Consistency:** S3 is **strongly consistent** for all reads, writes and LISTs (since December 2020). Upload `price.json`, then GET it: you get the new version immediately.
- **Uploads:**
  - **Single PUT:** up to **5 GB**.
  - **Multipart upload:** required above 5 GB, recommended above **100 MB**. Up to **10,000 parts**, each **5 MiB–5 GiB** (the last part can be smaller). Parts upload in parallel and retry on their own.
  - `aws s3 cp` and `aws s3 sync` switch to multipart **automatically** (default threshold 8 MB).
- **Incomplete multipart uploads** are invisible in the console but **you pay for their parts**. Always add a lifecycle rule `AbortIncompleteMultipartUpload` (see [4.1.2](../02-storage-classes-lifecycle/notes.md)).
- **Metadata:** system metadata (Content-Type, Content-Length, ETag, Last-Modified, storage class) + user metadata `x-amz-meta-*` (max 2 KB). You can't edit metadata in place; you **copy the object onto itself** with new metadata.
- **Tags:** up to 10 key-value tags per object. Used by lifecycle rules, IAM conditions and cost reports.
- **Checksums:** S3 checks data integrity with CRC64NVME (default for new uploads), CRC32, CRC32C, SHA-1 or SHA-256. The **ETag** is an MD5 only for simple, non-KMS uploads; never use it as a checksum for multipart objects.
- **Conditional writes:** `If-None-Match: *` on PUT means "create only if the key doesn't exist". Two order-export jobs can't overwrite each other's file.
- **Bucket types:**

| Bucket type | Use | Note |
|---|---|---|
| **General purpose** | 99 % of workloads (images, invoices, logs, backups) | This lesson |
| **Directory bucket** (S3 Express One Zone) | Single-digit millisecond reads in **one AZ** for ML / analytics | 💰 $0.124/GB-month in Mumbai; data in one AZ only |
| **Table bucket** (S3 Tables) | Apache Iceberg tables for analytics | Module 05/analytics |
| **Vector bucket** (S3 Vectors) | Storing and searching AI embeddings | GA Dec 2025 |

### 🔴 Advanced

- **Quotas:** 10,000 general purpose buckets per account by default (raise to 1 million via Service Quotas). Unlimited objects per bucket.
- **Request rate:** per **partitioned prefix**: at least **3,500 PUT/COPY/POST/DELETE** and **11,000 GET/HEAD** requests per second (GET doubled from 5,500 in November 2026). More prefixes = more throughput. Details in [4.1.6](../06-performance-events-monitoring/notes.md).
- **Byte-range GET:** `Range: bytes=0-1048575` reads part of an object. Used for parallel downloads and to read just the header of a big file.
- **S3 is an API, not a file system.** Rename = copy + delete. "Move a folder" of 1 million objects = 2 million requests. Design keys you never need to rename.
- **S3 Files** (April 2026) can mount a bucket as a file system (NFS) for apps that need file semantics. Still: new apps should use the S3 API.
- **S3 Select** is closed to new customers (since July 2024). Use Athena or S3 Object Lambda alternatives instead.

---

## 4. 🗺️ Architecture diagram

### 4a. ShopFast's buckets (one Region, one account per environment)

```mermaid
flowchart LR
  subgraph Mumbai["ap-south-1 (Mumbai) · account shopfast-prod"]
    W[("shopfast-web<br/>React build, CSS, JS")]
    I[("shopfast-images<br/>products/{id}/{size}.webp")]
    V[("shopfast-invoices<br/>invoices/2026/12/inv-1042.pdf")]
    L[("shopfast-logs<br/>alb/, cloudfront/, flow-logs/")]
    B[("shopfast-backups<br/>aurora-exports/")]
  end
  CF["CloudFront"] --> W
  CF --> I
  API["orders-api (ECS)"] -->|PutObject| V
  SELLER["Seller app"] -->|presigned PUT| I
  ALB["ALB"] -->|access logs| L
```

### 4b. Anatomy of one object

```
 Bucket: shopfast-images-<YOUR_ACCOUNT_ID>-ap-south-1-an        Region: ap-south-1
 ┌─────────────────────────────────────────────────────────────────────────────┐
 │ Key:       products/1042/front-800.webp      ← prefix "products/1042/"        │
 │ Data:      182 KB of image bytes             (max 50 TB, multipart > 100 MB)  │
 │ Metadata:  Content-Type: image/webp · Cache-Control: max-age=31536000         │
 │            x-amz-meta-seller-id: S-778                                        │
 │ Tags:      DataClass=public, Team=catalog                                     │
 │ Version:   3HL4kqtJlcpXroDTDmJ+rmSpXd3dIbrHY   (if versioning is on)          │
 │ Storage:   STANDARD · Encryption: SSE-S3 · Checksum: CRC64NVME                 │
 └─────────────────────────────────────────────────────────────────────────────┘
```

---

## 5. ⚖️ When to use / when NOT to use

| Need | Use | Why not S3? |
|---|---|---|
| Images, videos, PDFs, backups, logs, static website, data lake | **S3** | (S3 is the answer) |
| Boot disk or a database's data files for one EC2 instance | **EBS** | S3 has no block access or file locks |
| Many Linux servers sharing one folder (e.g. a legacy CMS uploads dir) | **EFS** (or S3 Files if data already lives in S3) | Apps expecting POSIX semantics |
| Windows file shares | **FSx for Windows** | SMB, NTFS permissions |
| Millions of tiny records read by key in < 10 ms (cart, session) | **DynamoDB** | S3 per-request cost and latency |
| Sub-10 ms reads of hot ML training data in one AZ | **S3 Express One Zone** | Standard adds tens of milliseconds |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **S3 → Create bucket.** Region `ap-south-1`. Name `shopfast-lab41-<YOUR_ACCOUNT_ID>-ap-south-1-an` with **Account regional namespace** selected (or any unique global name).
2. Keep **Object Ownership: ACLs disabled**, **Block all public access: on**, **Default encryption: SSE-S3**. Turn **Bucket Versioning: Enable**.
3. Add tags `Project=shopfast-lab41`, `Environment=lab`.
4. **Upload** a file into `images/products/1042/`. Open the object: note the key, ETag, storage class, metadata.

### 6b. AWS CLI 🟡

```bash
# Create a bucket in Mumbai (outside us-east-1 you must pass a LocationConstraint)
aws s3api create-bucket --bucket shopfast-lab41-<YOUR_ACCOUNT_ID>-x7k2 --region ap-south-1 \
  --create-bucket-configuration LocationConstraint=ap-south-1
# Expected: {"Location": "http://shopfast-lab41-<YOUR_ACCOUNT_ID>-x7k2.s3.amazonaws.com/"}

# Or: account regional namespace (CLI v2 from 2026; no global name clash)
aws s3api create-bucket --bucket shopfast-lab41-<YOUR_ACCOUNT_ID>-ap-south-1-an --bucket-namespace account-regional \
  --region ap-south-1 --create-bucket-configuration LocationConstraint=ap-south-1
# Expected: {"Location": "...-ap-south-1-an..."}

# Upload with a content type and cache header (the high-level "s3" commands pick multipart automatically)
aws s3 cp front-800.webp s3://<BUCKET>/images/products/1042/front-800.webp \
  --content-type image/webp --cache-control "max-age=31536000"
# Expected: upload: ./front-800.webp to s3://<BUCKET>/images/products/1042/front-800.webp

# List "folders" (common prefixes) one level deep
aws s3api list-objects-v2 --bucket <BUCKET> --prefix images/products/ --delimiter / --query 'CommonPrefixes[].Prefix'
# Expected: ["images/products/1042/"]

# Read an object's metadata without downloading it
aws s3api head-object --bucket <BUCKET> --key images/products/1042/front-800.webp \
  --query '{Size:ContentLength,Type:ContentType,Class:StorageClass,Enc:ServerSideEncryption}'
# Expected: {"Size": 186112, "Type": "image/webp", "Class": null, "Enc": "AES256"}   (null class = STANDARD)

# Create-only-if-absent: a second run fails instead of overwriting
aws s3api put-object --bucket <BUCKET> --key exports/orders-2026-12-20.csv --body orders.csv --if-none-match '*'
# Expected first time: {"ETag": "..."}; second time: An error occurred (PreconditionFailed)

# Find forgotten multipart uploads (you pay for their parts)
aws s3api list-multipart-uploads --bucket <BUCKET> --query 'Uploads[].[Key,Initiated]' --output table
# Expected: empty in a fresh bucket
```

Lab script: [code/cli/s3-basics-lab.sh](code/cli/s3-basics-lab.sh) (creates the shared lab bucket, saves its name in `.lab41.env`), [code/cli/cleanup.sh](code/cli/cleanup.sh) (empties all versions and deletes it). Helper: [code/cli/multipart_calc.py](code/cli/multipart_calc.py) (part size and count for any file size, offline).

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) creates a **production baseline bucket**: account-ID-based name, Object Ownership enforced, Block Public Access, SSE-S3 (or SSE-KMS + Bucket Key), versioning, TLS-only policy, abort-incomplete-multipart rule, and tags.

```hcl
resource "aws_s3_bucket_ownership_controls" "this" {
  bucket = aws_s3_bucket.this.id
  rule { object_ownership = "BucketOwnerEnforced" } # ACLs off: the bucket owner owns every object
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket                  = aws_s3_bucket.this.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- **One bucket per data type and environment** (`shopfast-prod-invoices`, `shopfast-dev-invoices`), so one policy and one lifecycle per purpose.
- Account-level **Block Public Access** on in every account. Only CloudFront reads public content (via OAC, [4.1.5](../05-static-website-cloudfront/notes.md)).
- Never put secrets or customer PII (personally identifiable information) in **keys or metadata**: they show up in logs and LIST results.
- Full security detail: [4.1.3](../03-security-encryption/notes.md).

### 📈 Scalability & HA
- S3 Standard already spans ≥ 3 AZs. Nothing to configure for AZ failure.
- For a **Region** failure: Cross-Region Replication to Singapore ([4.1.4](../04-versioning-replication/notes.md)).
- Spread hot keys across prefixes (`products/1042/…`, not one flat `uploads/` with 50k req/s).

### 👀 Monitoring & alerts
- CloudWatch daily storage metrics (`BucketSizeBytes`, `NumberOfObjects`) are free. Alarm on sudden drops (mass delete) or jumps.
- S3 Storage Lens dashboard for all buckets across accounts ([4.1.6](../06-performance-events-monitoring/notes.md)).

### 💰 Cost
- You pay for **storage + requests + data transfer out + optional features**. Upload into S3 is free.
- ShopFast images: 4 TB × $0.025 = **$100/month** storage. 300 million GETs through CloudFront cache misses ≈ 30M × $0.0004/1k = **$12**.
- Data transfer out to the internet: **$0.1093/GB** in Mumbai after 100 GB free → serve through **CloudFront** (S3 → CloudFront transfer is free).
- Kill forgotten multipart parts with a lifecycle rule.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Treating S3 like a disk (rename folders, append to files) | Millions of copy requests, slow jobs | Design immutable keys; write new objects |
| Hard-coding `us-east-1` in scripts | `IllegalLocationConstraintException`, wrong-Region data | Always pass `--region` and `LocationConstraint` |
| Bucket names with dots (`shop.fast.images`) | TLS certificate errors on virtual-hosted URLs | Use hyphens |
| Using the ETag as an MD5 for multipart files | "Corrupt file" false alarms | Use S3 checksums (CRC64NVME / SHA-256) |
| No abort rule for multipart uploads | Paying for invisible parts forever | `AbortIncompleteMultipartUpload` after 7 days |
| Turning off Block Public Access "to test something" | Data leak headlines | Keep it on; use presigned URLs or CloudFront |

---

## 9. 🧪 Practice lab

[Lab 1 (Easy)](../labs.md#-lab-1-easy-build-shopfasts-first-bucket-and-pay-less-for-old-files) creates the shared lab bucket with `s3-basics-lab.sh`, uploads images with metadata, does a multipart upload, then adds lifecycle rules from [4.1.2](../02-storage-classes-lifecycle/notes.md). Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **A 30 GB video upload fails with `EntityTooLarge`. Why?** A single PUT is limited to 5 GB. Use **multipart upload** (`aws s3 cp` does it automatically).
2. **A job writes `report.json` and a second job reads it 1 ms later. Can it read the old version?** No. S3 has **strong read-after-write consistency** for PUTs, overwrites, deletes and LISTs.
3. **Your bucket bill shows storage for 200 GB, but `aws s3 ls --recursive --summarize` shows 40 GB. Where is the rest?** Likely **incomplete multipart uploads** and/or **old object versions**. Add lifecycle rules for both.
4. **You need 4,000 PUTs per second into one bucket. What do you check?** 3,500 PUT/s is per **partitioned prefix**. Spread writes across prefixes (e.g. by date/hour or order ID); S3 scales partitions automatically.
5. **Which storage would you choose for a shared `/var/www/uploads` on 6 EC2 instances running a legacy PHP app?** **EFS** (POSIX shared file system). For new code, write directly to S3.

---

## 11. 📝 Cheat sheet

- Bucket = Region-scoped container · object up to **50 TB** · single PUT **5 GB** · multipart **10,000 parts**, 5 MiB–5 GiB.
- Strong consistency · 11 nines durability · Standard ≥ 3 AZs.
- Defaults: BPA on, ACLs off, SSE-S3 on, SSE-C blocked.
- 3,500 writes + 11,000 reads per second **per prefix**.
- Mumbai: $0.025/GB-month, $0.005/1k PUT, $0.0004/1k GET, $0.1093/GB out.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [4.1.2 Storage classes & lifecycle](../02-storage-classes-lifecycle/notes.md): move boxes to cheaper shelves as they get old.
