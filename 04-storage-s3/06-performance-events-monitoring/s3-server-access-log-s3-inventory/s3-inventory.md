# S3 Inventory

S3 Inventory gives you a daily or weekly report that lists the files in your bucket and their details.

Related notes: [s3-server-access-logs.md](s3-server-access-logs.md), [s3-lifecycle.md](s3-lifecycle.md), [s3-encryption.md](s3-encryption.md)

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. What is in the report?](#2-what-is-in-the-report)
- [3. Rules to remember](#3-rules-to-remember)
- [4. Turn on Inventory](#4-turn-on-inventory)
- [5. Where the report is saved](#5-where-the-report-is-saved)
- [6. Inventory or access logs?](#6-inventory-or-access-logs)
- [7. Production example: a rising bill](#7-production-example-a-rising-bill)
- [8. Common problems](#8-common-problems)
- [9. Quick revision](#9-quick-revision)
- [References](#references)

## 1. The idea in simple words

Think of the stock list of a storeroom. It shows every item and its details.

Use Inventory to:

- Find files that aren't encrypted with SSE-KMS
- Find large, old files to move to cheaper storage
- Find old versions that cost money
- Give a file list to **S3 Batch Operations**, which runs one action on many files

For millions of files, it is easier than listing the bucket again and again.

## 2. What is in the report?

The bucket name and file name (key) are always included. You choose the rest:

| Field | Helps you find |
|---|---|
| Size | Large files |
| Last modified date | Old files |
| Storage class | Files still in an expensive class |
| Encryption status | Files using `SSE-S3`, `SSE-KMS`, `DSSE-KMS`, `SSE-C` or `NOT-SSE` (none) |
| Replication status | Files that failed to copy |
| Object Lock settings | Files that are locked, and until when |
| Lifecycle expiration date | Files that will be deleted soon |

If you include all versions, the report also shows the version ID, whether it is the latest version, and delete markers.

> The encryption status shows the **type** of encryption, not **which** KMS key was used.

### Report formats

| Format | Use it for |
|---|---|
| **CSV** | Opening in Excel, or giving the list to S3 Batch Operations |
| **ORC** or **Parquet** | Searching large reports with Athena |

## 3. Rules to remember

- Reports are **daily or weekly**. Weekly reports are made every Sunday (UTC).
- The first report can take up to **48 hours**.
- The destination bucket must be in the **same Region**. It can belong to a **different account**.
- It is a **snapshot**. Files added or deleted very recently may be missing or still shown.
- You can limit it to one prefix, and set up more than one inventory for a bucket.

### Cost

You pay for each million files listed, plus storage for the reports. An AWS blog post gives **$0.0025 per million files listed**. At that price, one report on 50 million files costs about $0.13. Check the [S3 pricing page](https://aws.amazon.com/s3/pricing/) before planning costs.

## 4. Turn on Inventory

This example lists `awswithsandeep` every week and saves the report in `awswithsandeep-reports`.

**Step 1. Let S3 write to the destination bucket.** The console adds this policy for you. With the CLI, save it as `policy.json`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowInventoryReports",
      "Effect": "Allow",
      "Principal": {
        "Service": "s3.amazonaws.com"
      },
      "Action": "s3:PutObject",
      "Resource": "arn:aws:s3:::awswithsandeep-reports/*",
      "Condition": {
        "ArnLike": {
          "aws:SourceArn": "arn:aws:s3:::awswithsandeep"
        },
        "StringEquals": {
          "aws:SourceAccount": "111122223333",
          "s3:x-amz-acl": "bucket-owner-full-control"
        }
      }
    }
  ]
}
```

**Step 2. Describe the report.** Save this as `inventory.json`:

```json
{
  "Id": "weekly-report",
  "IsEnabled": true,
  "IncludedObjectVersions": "All",
  "Schedule": {
    "Frequency": "Weekly"
  },
  "OptionalFields": [
    "Size",
    "LastModifiedDate",
    "StorageClass",
    "EncryptionStatus",
    "ReplicationStatus"
  ],
  "Destination": {
    "S3BucketDestination": {
      "AccountId": "111122223333",
      "Bucket": "arn:aws:s3:::awswithsandeep-reports",
      "Prefix": "inventory",
      "Format": "CSV",
      "Encryption": {
        "SSES3": {}
      }
    }
  }
}
```

`"IncludedObjectVersions": "All"` includes old versions. Use `"Current"` if you want only the latest files.

**Step 3. Apply both:**

```bash
# The policy goes on the DESTINATION bucket
# (this replaces any policy already on that bucket)
aws s3api put-bucket-policy --bucket awswithsandeep-reports --policy file://policy.json

# The inventory setting goes on the SOURCE bucket
aws s3api put-bucket-inventory-configuration --bucket awswithsandeep \
  --id weekly-report --inventory-configuration file://inventory.json

# Check it
aws s3api list-bucket-inventory-configurations --bucket awswithsandeep
```

## 5. Where the report is saved

```text
awswithsandeep-reports/
└── inventory/awswithsandeep/weekly-report/
    ├── 2026-12-27T01-00Z/
    │   ├── manifest.json        <- start here: lists the data files
    │   └── manifest.checksum
    ├── data/
    │   └── <name>.csv.gz        <- the file list
    └── hive/                    <- used by Athena
```

In CSV reports, file names are URL-encoded, so decode them before you use them.

## 6. Inventory or access logs?

| | S3 Inventory | Server Access Logs |
|---|---|---|
| Answers | What files do I have? | Who did what, and when? |
| Records | Files and their details | Requests |
| Timing | Daily or weekly | Within a few hours, best effort |
| Destination bucket | Same Region, any account | Same Region, same account |
| Search with | Athena | Athena |
| Cost | Per million files listed, plus storage | Storage only |

**Easy rule:** to check the files themselves, use Inventory. To investigate activity, use access logs.

## 7. Production example: a rising bill

`awswithsandeep` has 50 million files, and the bill suddenly goes up:

1. **Inventory** shows 20 TB of old versions.
2. **Access logs** show no reads of those versions in the logged period.
3. The team confirms that nobody needs them for recovery or legal reasons.
4. A **lifecycle rule** deletes the old versions.

> Don't skip step 3. Access logs are best effort, so they can't prove that a file was never read, and deleting old versions is permanent.

## 8. Common problems

| Problem | What to check |
|---|---|
| No report yet | Has it been 48 hours? |
| Report never arrives | Does the destination bucket's policy allow `s3.amazonaws.com`? Is there a `Deny` that blocks it? |
| Report can't be opened with SSE-KMS | Use your own KMS key, and allow S3 in its key policy. The AWS managed key (`aws/s3`) isn't supported |
| A new file isn't in the report | The report is a snapshot. Check the next one |

## 9. Quick revision

- **Inventory** answers: what files do I have?
- **Daily or weekly**, and the first report can take 48 hours.
- **CSV** is for Excel and Batch Operations, and **Parquet** or **ORC** is for Athena.
- **Destination:** same Region, and any account.
- **Best for** checking encryption, old versions and storage cost.

## References

- [S3 Inventory](https://docs.aws.amazon.com/AmazonS3/latest/userguide/storage-inventory.html)
- [Configuring S3 Inventory](https://docs.aws.amazon.com/AmazonS3/latest/userguide/configure-inventory.html)
- [Where the report is saved](https://docs.aws.amazon.com/AmazonS3/latest/userguide/storage-inventory-location.html)
- [AWS blog post with the Inventory price](https://aws.amazon.com/blogs/storage/a-step-by-step-guide-to-synchronize-data-between-amazon-s3-buckets/)
