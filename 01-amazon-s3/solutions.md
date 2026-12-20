# 4.1 Amazon S3: Lab solutions

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Reading: free |
| **Learning outcomes** | Check your answers and understand **why**, not just what |

---

## 🟢 Lab 1 (Easy)

### Part A: paper

1. **No.** A single PUT is limited to **5 GB**. 70 GB ÷ 8 MiB ≈ **8,960 parts**, under the 10,000-part limit, so it works (`aws s3 cp` does it automatically). At 100 GB the CLI would need a bigger part size (`multipart_calc.py 100GB` → 16 MB).
2. At depth 2, all three share `images/`. At depth 3, the first two are `images/products/` and the third is `images/uploads/`. S3 partitions on **prefixes of any length** it chooses, so what matters is that keys **spread** early (`products/1042/` and `products/1043/` can become separate partitions).
3. Standard (0–30 d) → **Standard-IA** at 30 d → **Glacier Instant Retrieval** at 365 d, **no** Deep Archive (support needs millisecond access). Expire only if the legal retention allows (e.g. 2,555 days = 7 years).

### Part C: questions

1. **128 KB minimum billable size.** 12 million × 128 KB ≈ 1,465 GB billed × $0.0138 ≈ **$20.2/month**, versus 12 million × 4 KB ≈ 46 GB × $0.025 ≈ **$1.1/month** in Standard. Plus $0.01 per 1,000 transitions = $120 one-time. Thumbnails stay in **Standard** (or Intelligent-Tiering, which doesn't monitor or charge objects < 128 KB).
2. Deep Archive costs ~$0.002/GB-month but needs a **restore of 12–48 hours** and has a **180-day minimum**. A customer asking for an invoice today can't wait two days. Great for audit logs, wrong for invoices.
3. `AbortIncompleteMultipartUpload` (7 days) in the `abort-mpu-and-markers` rule.

---

## 🟡 Lab 2 (Medium)

### Part A

- **Why 403 over HTTP is the policy, not privacy:** the request was **signed** with valid credentials (presigned URL) and returned **200 over HTTPS**. The only difference in the HTTP request is the transport, so the `DenyInsecureTransport` statement (`aws:SecureTransport = false`) is what refused it.
- **Expiry:** a presigned URL stops at the **earliest** of: its `X-Amz-Expires`, the **expiry of the credentials that signed it** (SSO session ≈ 1 hour, then 403 `ExpiredToken`), or a permission change. For long-lived links use CloudFront signed URLs.
- **BPA refused the policy** because `BlockPublicPolicy = true` rejects any bucket policy that grants public access (`Principal: "*"` without restricting conditions). The security team's guard is to lock this at the **account** level and deny changes with an SCP.

### Part B

- `aws s3 rm --recursive` sends `DeleteObject` **without version IDs**. In a versioned bucket that creates **delete markers**, nothing is destroyed. `undelete.py` deletes the markers (by their version IDs), so the previous versions become current again.
- **Rollback of `price.json`:** copying an old version on top creates a **new** version (v3) with the old content. The full history stays (v1, v2, v3), which is good for audits.
- **`--since`:** after a real incident you want to undo **only** the bad run's deletes (e.g. after 18:00 today), not resurrect files that were deleted on purpose last month.

### Part C (bonus)

- Replication only applies to objects written **after** the rule exists. Copy existing objects with **S3 Batch Replication** (one-time job), or `aws s3 sync` for a small lab.
- `PENDING` → `COMPLETED` takes seconds to minutes. Without RTC there is no SLA; with RTC, 99.99 % within 15 minutes.

---

## 🔴 Lab 3 (Real-world)

1. **Deploy order:** the new `index.html` references new hashed files. If `index.html` goes first, users load it and request CSS/JS that doesn't exist yet (404 → white screen). Assets first, `index.html` last. Hashed assets never change, so they never need invalidation: only `/index.html` does (and it is `no-cache` anyway, so the invalidation just clears the edge copy faster).
2. **Infinite loop.** `images/uploads/…/front-800.webp` matches the prefix filter. (The `.jpg` suffix filter would save you this time, but a resizer that outputs `.jpg` would not be saved.) Each output fires a new event → new resize → new output… thousands of invocations per minute and a huge bill. Write to `images/products/` (or another bucket), keep filters narrow, and set Lambda reserved concurrency as a fuse.
3. `uploads/2026-12-20/` gets ~47 % of keys → ~3,800 PUT/s at an 8,000 PUT/s peak, above 3,500 per prefix → **503 SlowDown**. Put the seller ID first: `uploads/S-778/2026-12-20/front.jpg`, or a short hash `uploads/7f/3a/<uuid>.jpg`.
4. **Region outage design:** CRR from the Mumbai site bucket to a Singapore bucket (versioned, private) + a second OAC origin + a CloudFront **origin group** with failover on 403/404/5xx. Bucket policies in both Regions allow the same distribution ARN. (For images, the same pattern; for invoices, CRR with KMS keys in both Regions.)

### What a senior engineer would add

- Terraform for everything (the `code/terraform/` folders), GitHub Actions with an OIDC role for deploys, WAF on the distribution, CloudWatch alarms on 5xx and SQS age, Storage Lens weekly reviews, and Object Lock on backups in a separate account.

---

Back to: [labs.md](labs.md) · [README.md](README.md) · [cheatsheet.md](cheatsheet.md)
