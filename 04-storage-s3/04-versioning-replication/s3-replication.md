# S3 Replication

S3 Replication automatically copies new files from one bucket to another. The other bucket can be in the same Region, a different Region, or another AWS account.

Related notes: [s3-versioning-and-object-lock.md](s3-versioning-and-object-lock.md), [s3-encryption.md](s3-encryption.md), [s3-lifecycle.md](s3-lifecycle.md)

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. Same Region or cross-Region?](#2-same-region-or-cross-region)
- [3. What you need first](#3-what-you-need-first)
- [4. New files and old files](#4-new-files-and-old-files)
- [5. What happens when you delete?](#5-what-happens-when-you-delete)
- [6. No chaining](#6-no-chaining)
- [7. How to check replication](#7-how-to-check-replication)
- [8. Production examples](#8-production-examples)
- [9. Common problems](#9-common-problems)
- [10. Quick revision](#10-quick-revision)

## 1. The idea in simple words

Think of important house papers. You keep the originals at home and send a photocopy of every new paper to your parents' house. If something happens at home, the copy is safe.

| House papers | S3 |
|---|---|
| Your home | **Source** bucket |
| Your parents' house | **Destination** bucket |
| Sending each new photocopy | **Replication rule** |

One source bucket can copy to more than one destination.

## 2. Same Region or cross-Region?

| | SRR (Same-Region Replication) | CRR (Cross-Region Replication) |
|---|---|---|
| Copies to | The same Region | Another Region |
| Example | Mumbai to Mumbai | Mumbai to Singapore |
| Use it for | Collecting logs in one bucket, feeding a test account | Disaster recovery, compliance, users far away |
| Data transfer cost between Regions | No | Yes |

Both also cost storage for the second copy, plus request charges.

## 3. What you need first

1. **Versioning on in both buckets.**
2. An **IAM role** that lets S3 read the source and write to the destination.
3. A **replication rule** for the whole bucket, or only a prefix or tag.
4. For another account, a **bucket policy** on the destination that allows the copy.
5. For SSE-KMS files, turn on KMS replication in the rule and give the role permission to use both keys. For CRR, the destination needs a key in its own Region.

## 4. New files and old files

| Type | Copies | When |
|---|---|---|
| **Live replication** | Files uploaded **after** you create the rule | Automatically |
| **Batch Replication** | Files that were **already there** | When you run a job |

> Many people forget Batch Replication, so their old files are never copied.

Replication is **asynchronous**: most files copy within minutes, but some take longer. **Replication Time Control (RTC)** is a paid option designed to copy 99.99% of new objects within 15 minutes.

## 5. What happens when you delete?

| In the source bucket | In the destination bucket |
|---|---|
| Delete **without** a version ID (adds a delete marker) | The file stays visible, **unless** you turn on delete marker replication |
| Delete **with** a version ID (permanent) | The copy **stays**. This delete is never replicated |
| A lifecycle rule deletes the file | The copy **stays**. Give the destination its own lifecycle rule |

The second row protects you if someone deletes the source data on purpose.

Delete marker replication is set in the **replication rule**, not on each object. It doesn't work with rules that filter by tag.

## 6. No chaining

If A copies to B, and B copies to C, a file uploaded to A does **not** reach C automatically.

```text
Does not work:   A --> B --> C     (the file stops at B)

Works:           A --> B
                 A --> C           (a second rule from A)
```

You can also run Batch Replication from B to C.

## 7. How to check replication

```bash
aws s3api head-object --bucket awswithsandeep --key invoices/1001.pdf \
  --query ReplicationStatus
```

| Status | Meaning |
|---|---|
| `PENDING` | Waiting to copy |
| `COMPLETED` | Copied |
| `FAILED` | Not copied. See [common problems](#9-common-problems) |
| `REPLICA` | This file is itself a copy |
| `null` | No replication rule applied to this file |

In production, don't check files one by one:

| Tool | What it tells you |
|---|---|
| CloudWatch metrics | Bytes pending, replication latency, operations pending and operations failed |
| S3 event notification | Sends an alert when a file fails to replicate |

CloudWatch replication metrics must be turned on in the rule. They come with RTC.

## 8. Production examples

| Example | How replication is used |
|---|---|
| Bank | Copies records from Mumbai to Hyderabad, so both copies stay in India |
| Central logging | Many app buckets send logs to one security account |
| Global app | Files are copied closer to users in another Region |
| Test environment | New production files are copied to a test bucket |

> **Warning: replication doesn't replace backup.** If someone uploads a wrong or corrupted file, that is copied too. Versioning lets you go back to the good version.

> **Be careful copying production data to test.** It may contain customer details.

## 9. Common problems

| Problem | What to check |
|---|---|
| Nothing is copied | Is versioning on in both buckets? Is the rule enabled? Does the prefix or tag match? |
| Old files are missing | Run Batch Replication |
| Status is `FAILED` | The IAM role's permissions, KMS permissions, and versioning on the destination |
| SSE-KMS files are not copied | Is KMS replication turned on in the rule? Can the role use both keys? |
| Copy to another account fails | The bucket policy on the destination |
| Deleted file still shows in the destination | This is normal unless delete marker replication is on |

## 10. Quick revision

- **Versioning** must be on in both buckets.
- **SRR** is the same Region, and **CRR** is another Region.
- **Live** is for new files, and **batch** is for old files.
- **RTC** is the paid option for copying within 15 minutes.
- **Permanent deletes** are never replicated.
- **No chaining:** A to B to C needs a separate rule from A to C.
- **Replication is not a backup.**
