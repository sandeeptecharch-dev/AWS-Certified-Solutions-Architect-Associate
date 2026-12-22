# 4.1.4 Versioning, replication & Object Lock: the undo button, the second warehouse and the vault nobody can empty

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [4.1.1 S3 fundamentals](../01-s3-fundamentals/notes.md), [4.1.3 Security](../03-security-encryption/notes.md) |
| **Estimated cost** | Versioning: free, but 💰 **every old version is billed** like a normal object. Replication: 💰 storage in the second bucket + **inter-Region transfer $0.086/GB** (Mumbai → Singapore) + PUT requests; RTC adds **$0.015/GB**. Object Lock: free. Lab: **< $0.02** |
| **Learning outcomes** | Recover deleted or overwritten objects with versioning, explain delete markers, design Cross-Region and Same-Region Replication (with KMS and RTC), and protect backups and audit logs from deletion (even by admins and ransomware) with Object Lock |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, `undelete.py --sample`). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> **Diwali sale night, 11:40 PM.** A cleanup script meant for `shopfast-dev-images` ran against **`shopfast-prod-images`**: `aws s3 rm --recursive`.
> 41,000 product images vanished. Product pages showed broken images for 6 hours. Versioning was **off**, so the only copy was an old laptop sync.
> After the incident: **versioning on** every prod bucket, **replication** to Singapore, and backups in an **Object Lock** bucket that even the root user can't empty. The next accidental delete was undone in **4 minutes**.

---

## 2. 🧠 Simple analogy

| Warehouse | S3 |
|---|---|
| Every time a box is replaced, the old box is kept on a back shelf with a date sticker | **Versioning** (each object gets a `VersionId`) |
| "Throwing a box away" just puts a **"discarded" sign** in front of it; remove the sign and the box is back | **Delete marker** |
| A **second warehouse in another city** receives a copy of every new box automatically | **Cross-Region Replication (CRR)** |
| A second warehouse in the **same city** (e.g. for another company department) | **Same-Region Replication (SRR)** |
| A courier contract that promises "copied within 15 minutes, or money back" | **Replication Time Control (RTC)** |
| A **bank vault with a time lock**: nobody, not even the manager, can open it before the date | **Object Lock, compliance mode** |
| The same vault, but the **head of security** has an override key | **Object Lock, governance mode** |
| A court order: "keep this box until further notice" | **Legal hold** |

---

## 3. 🔍 Concept explained

### 🟢 Basic: versioning

- A bucket is **Unversioned** (default), **Enabled**, or **Suspended**. Once enabled, it can never go back to unversioned, only suspended.
- With versioning **Enabled**:
  - **Overwrite** = new version on top; old version kept (noncurrent).
  - **Delete without a version ID** = S3 adds a **delete marker**. The object "disappears" from normal LIST/GET, but all versions are still there.
  - **Undelete** = delete the **delete marker**.
  - **Delete with a version ID** = that version is **permanently** gone.
- **Every version is billed.** A 10 MB image overwritten 30 times = 300 MB of storage. Always pair versioning with `NoncurrentVersionExpiration` ([4.1.2](../02-storage-classes-lifecycle/notes.md)).
- **MFA Delete:** extra protection: permanently deleting versions or changing the versioning state needs the **root user's MFA code**. Only the root user can enable it, only via CLI/API. In practice, Object Lock + SCPs are easier to run.

### 🟡 Intermediate: replication

- **Replication** copies objects **asynchronously** from a source bucket to one or more destination buckets.
  - **CRR** (Cross-Region): DR (disaster recovery), lower latency for users in another Region, compliance copies.
  - **SRR** (Same-Region): aggregate logs from many buckets, copy prod data to a test account, keep a copy in a separate account.
- **Requirements:** versioning **on both** buckets; an **IAM role** S3 can assume; permissions on both sides (bucket policy on destination when cross-account); for SSE-KMS objects, KMS permissions on both keys.
- **What replicates:** **new** objects after the rule exists (old objects need **S3 Batch Replication**), metadata, tags, Object Lock settings. Delete markers **only if** you turn on *delete marker replication*. **Permanent deletes (with version ID) are never replicated** (protects against malicious deletes).
- **Not chained:** A → B → C does not happen automatically. A replicates to B; B needs its own rule to C.
- **Replica in another storage class:** destination can be Standard-IA or Glacier (cheap DR copy).
- **Ownership override:** in cross-account replication, make the destination account own the replicas (`AccessControlTranslation`), so the source account can't touch the DR copy.
- **Replication Time Control (RTC):** **99.99 % of objects replicated within 15 minutes** (SLA), plus replication metrics and events. 💰 $0.015/GB extra.
- **Two-way replication** (+ *replica modification sync*) keeps two active buckets in sync, often with **Multi-Region Access Points** in front.

### 🔴 Advanced: Object Lock (WORM)

- **WORM** = Write Once, Read Many. Object Lock stops a **version** from being deleted or overwritten for a period.
- Needs versioning. Can be enabled at bucket creation **or on an existing bucket**.
- **Retention modes:**

| Mode | Who can delete/shorten before the date? | Use |
|---|---|---|
| **Governance** | Users with `s3:BypassGovernanceRetention` + header `x-amz-bypass-governance-retention:true` | Protect from mistakes, allow a security team override |
| **Compliance** | **Nobody**, not even the root user. Retention can be extended, never shortened | Regulations (SEC 17a-4, RBI-style audit trails), ransomware-proof backups |

- **Legal hold:** on/off flag with no date. Blocks deletion until removed (`s3:PutObjectLegalHold`).
- **Default retention** on the bucket (e.g. compliance, 90 days) applies to every new object.
- ⚠️ **Compliance mode is truly permanent.** A test bucket with 10 years of compliance retention can only be deleted by **closing the AWS account**. Use **governance** and short periods in labs.
- **Ransomware pattern:** an attacker with admin keys deletes buckets and backups. Defences: Object Lock (compliance) on backups, replicas in a **separate account** owned by the destination, SCP denying `s3:PutBucketVersioning`/`s3:DeleteBucket` on backup buckets, AWS Backup vault lock.

---

## 4. 🗺️ Architecture diagram

### 4a. Versioning: what really happens

```
 Key: images/products/1042/front-800.webp
 ──────────────────────────────────────────────────────────────────────────────
 10:00 PUT   → v1 (current)
 11:00 PUT   → v2 (current)       v1 (noncurrent, still billed)
 23:40 DELETE→ ⛔ delete marker (current)   v2, v1 (noncurrent)     GET → 404
 23:44 DELETE delete-marker-id     → v2 is current again             GET → 200 ✅
 ──────────────────────────────────────────────────────────────────────────────
 aws s3 rm --recursive on a versioned bucket = 41,000 delete markers, zero data lost
```

### 4b. ShopFast DR: Mumbai → Singapore, backups in a locked vault account

```mermaid
flowchart LR
  subgraph Prod["Account shopfast-prod · ap-south-1 (Mumbai)"]
    IMG[("shopfast-prod-images<br/>versioning on")]
    INV[("shopfast-prod-invoices<br/>SSE-KMS")]
  end
  subgraph DR["Account shopfast-prod · ap-southeast-1 (Singapore)"]
    IMGDR[("images replica<br/>Standard-IA")]
    INVDR[("invoices replica<br/>KMS key in Singapore")]
  end
  subgraph Vault["Account shopfast-backup (separate)"]
    BK[("shopfast-backup-vault<br/>Object Lock: COMPLIANCE 35 days<br/>replicas owned by backup account")]
  end
  IMG -->|"CRR (new objects)"| IMGDR
  INV -->|"CRR + RTC 15 min"| INVDR
  INV -->|"SRR cross-account"| BK
```

---

## 5. ⚖️ When to use / when NOT to use

| Need | Use | Alternative / note |
|---|---|---|
| Undo accidental deletes or overwrites | **Versioning** + noncurrent expiration | AWS Backup for S3 (point-in-time restore, central policy) |
| Survive a Region outage | **CRR** (+ RTC if you need an RPO of 15 min) | Multi-Region Access Points for active-active |
| Copy prod data to another account | **SRR / CRR cross-account** with owner override | S3 Batch Operations copy for one-off |
| Copy objects that already exist | **S3 Batch Replication** | `aws s3 sync` for small sets |
| Backups that nobody can delete for N days | **Object Lock compliance** | AWS Backup Vault Lock |
| Protection with an emergency override | **Object Lock governance** | MFA Delete (root only, awkward) |
| Temporary files, build caches | Versioning **off** | Nothing to undo, versions just cost money |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. Bucket → **Properties → Bucket Versioning → Enable**.
2. Upload `price.json` twice with different content. Toggle **Show versions**: two versions.
3. Delete `price.json`. With **Show versions** on, you see a **Delete marker**. Select the marker → **Delete** → the file is back.
4. **Management → Replication rules → Create**: source = whole bucket, destination = a bucket in `ap-southeast-1` (versioning on), new IAM role, storage class Standard-IA, optionally **RTC**.
5. New bucket → **Object Lock: Enable** → default retention **Governance, 1 day** (lab only).

### 6b. AWS CLI 🟡

```bash
# Turn on versioning
aws s3api put-bucket-versioning --bucket <BUCKET> --versioning-configuration Status=Enabled
# Expected: no output; get-bucket-versioning → {"Status": "Enabled"}

# See every version and delete marker of one key
aws s3api list-object-versions --bucket <BUCKET> --prefix config/price.json \
  --query '{V:Versions[].[VersionId,IsLatest,LastModified],DM:DeleteMarkers[].[VersionId,IsLatest]}'
# Expected: 2 versions + 1 delete marker (IsLatest=true) after a delete

# Undelete: remove the delete marker
aws s3api delete-object --bucket <BUCKET> --key config/price.json --version-id <DELETE_MARKER_VERSION_ID>
# Expected: {"DeleteMarker": true, "VersionId": "<DELETE_MARKER_VERSION_ID>"}

# Restore an older version by copying it on top (creates a new current version)
aws s3api copy-object --bucket <BUCKET> --key config/price.json \
  --copy-source "<BUCKET>/config/price.json?versionId=<OLD_VERSION_ID>"
# Expected: {"VersionId": "<NEW_VERSION_ID>", "CopyObjectResult": {...}}

# Apply a replication rule (role and destination must exist; see replication.json)
aws s3api put-bucket-replication --bucket <BUCKET> --replication-configuration file://replication.json
# Expected: no output; head-object on a NEW object later shows "ReplicationStatus": "COMPLETED"

# Object Lock: create a bucket with lock enabled, default GOVERNANCE 1 day (lab-safe)
aws s3api create-bucket --bucket <LOCK_BUCKET> --region ap-south-1 \
  --create-bucket-configuration LocationConstraint=ap-south-1 --object-lock-enabled-for-bucket
aws s3api put-object-lock-configuration --bucket <LOCK_BUCKET> --object-lock-configuration \
  '{"ObjectLockEnabled":"Enabled","Rule":{"DefaultRetention":{"Mode":"GOVERNANCE","Days":1}}}'
# Expected: no output; deleting a version now fails with AccessDenied until bypass or expiry
```

Files: [code/cli/versioning-lab.sh](code/cli/versioning-lab.sh), [code/cli/replication-lab.sh](code/cli/replication-lab.sh), [code/cli/replication-cleanup.sh](code/cli/replication-cleanup.sh). Helper: [code/cli/undelete.py](code/cli/undelete.py) finds delete markers under a prefix and removes them (**dry run by default**), the "undo `rm --recursive`" button; `--sample` runs offline.

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) builds a **source bucket in Mumbai** and a **replica in Singapore** (two provider aliases), the replication IAM role with least privilege, a replication rule (Standard-IA replicas, delete marker replication, optional RTC), and an optional **Object Lock backup bucket** (governance by default).

```hcl
resource "aws_s3_bucket_replication_configuration" "dr" {
  role   = aws_iam_role.replication.arn
  bucket = aws_s3_bucket.source.id
  rule {
    id     = "images-to-singapore"
    status = "Enabled"
    filter {}
    delete_marker_replication { status = "Enabled" }
    destination {
      bucket        = aws_s3_bucket.replica.arn
      storage_class = "STANDARD_IA"
    }
  }
  depends_on = [aws_s3_bucket_versioning.source]
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- Versioning on **every prod bucket**. SCP denies `s3:PutBucketVersioning` (suspend) outside the platform role.
- DR and backup copies in a **separate account** with owner override: a compromised prod admin can't delete them.
- Backups: **Object Lock compliance, 35 days**. Audit logs: compliance, 7 years (with lifecycle to Deep Archive).
- Replicating SSE-KMS objects: the replication role needs `kms:Decrypt` on the source key and `kms:Encrypt` on the destination key (a **multi-Region key** makes this simpler).

### 📈 Scalability & HA
- S3 already survives an AZ loss. CRR is for **Region** loss and latency.
- RPO (Recovery Point Objective) with plain CRR: usually seconds to minutes, **no SLA**. With RTC: 15 minutes, **with SLA**.
- Pre-existing objects: run **Batch Replication** once after creating the rule.
- Failover: apps read from the Singapore bucket (config switch) or from a **Multi-Region Access Point** with failover controls.

### 👀 Monitoring & alerts
- RTC metrics in CloudWatch: `ReplicationLatency`, `BytesPendingReplication`, `OperationsPendingReplication`, `OperationsFailedReplication`. Alarm on failed > 0.
- S3 event `s3:Replication:OperationFailedReplication` → SNS.
- Alarm on CloudWatch `NumberOfObjects` dropping, and on spikes of `DeleteRequests` (request metrics) → someone is deleting in bulk.

### 💰 Cost
- Versioning: watch noncurrent bytes in **Storage Lens**. Keep 3 versions / 30 days for images.
- CRR of 4 TB images + 100 GB/month new: one-time Batch Replication ~4,000 GB × ~$0.086 ≈ **$344**, then ~**$9/month** transfer + replica storage in Standard-IA ($0.0138/GB-month in Singapore).
- Replicate **only what you need** (filter by prefix or tag: `invoices/`, not `tmp/`).
- Object Lock itself is free; the locked data is billed until retention ends (you can't delete it early, so size retention carefully).

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Versioning on, no noncurrent rule | Bill doubles quietly | `NoncurrentVersionExpiration` |
| Expecting replication to copy existing objects | DR bucket is half empty | S3 Batch Replication |
| Expecting deletes to replicate | DR still has "deleted" files | Enable delete marker replication (versioned deletes never replicate, by design) |
| Replicating SSE-KMS objects without KMS permissions | `FAILED` replication status | Replication role: decrypt source key, encrypt destination key; turn on KMS object replication |
| Compliance mode in a lab, 10 years | Bucket can't be deleted (ever) | Governance + 1 day in labs |
| Suspending versioning "to save money" | Old versions remain and still bill; new deletes are permanent | Lifecycle noncurrent expiration instead |
| A → B → C chain | C never gets data | Separate rule on B, or A → B and A → C |

---

## 9. 🧪 Practice lab

[Lab 2 (Medium), part 2](../labs.md#-lab-2-medium-lock-the-gate-then-undo-a-disaster) simulates the Diwali `rm --recursive` on the lab bucket and recovers every object with `undelete.py`. Optional: set up CRR to Singapore with `replication-lab.sh`. Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **A user ran `aws s3 rm --recursive` on a versioned bucket. Is the data lost?** No. S3 added **delete markers**. Delete the markers (or copy previous versions on top) to restore.
2. **Compliance requires that log files can't be deleted by anyone, including administrators, for 7 years. What do you use?** **S3 Object Lock in compliance mode**, 7-year retention (plus lifecycle to Deep Archive for cost).
3. **You enabled CRR but objects uploaded last month aren't in the destination. Why?** Replication applies to **new** objects only. Use **S3 Batch Replication** for existing ones.
4. **The business needs proof that 99.99 % of objects are copied to the DR Region within 15 minutes. Feature?** **S3 Replication Time Control (RTC)**.
5. **How do you protect backups from an attacker who steals prod admin credentials?** Replicate to a **separate backup account** with ownership override, **Object Lock compliance** on the backup bucket, and SCPs blocking deletion/versioning changes.

---

## 11. 📝 Cheat sheet

- Versioning: Unversioned → Enabled ↔ Suspended (never back). Delete = **delete marker**. Every version billed.
- CRR / SRR: both buckets versioned, IAM role, async, **new objects only** (Batch Replication for old), permanent deletes never replicate.
- RTC: **15 min, 99.99 %**, + metrics, +$0.015/GB.
- Object Lock: governance (bypass permission) vs **compliance (nobody)**; legal hold = no date.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [4.1.5 Static website & CloudFront](../05-static-website-cloudfront/notes.md): open branch stores near every customer.
