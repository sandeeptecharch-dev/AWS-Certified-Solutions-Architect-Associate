# S3 Storage Lens

S3 Storage Lens is a dashboard that shows how much storage you use across all your buckets, and where you can save money.

Related notes: [s3-lifecycle.md](s3-lifecycle.md), [s3-inventory.md](s3-inventory.md), [s3-storage-classes.md](s3-storage-classes.md)

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. What can it show?](#2-what-can-it-show)
- [3. Free or advanced?](#3-free-or-advanced)
- [4. Rules to remember](#4-rules-to-remember)
- [5. How to use it](#5-how-to-use-it)
- [6. Storage Lens or Inventory?](#6-storage-lens-or-inventory)
- [7. Production example](#7-production-example)
- [8. Quick revision](#8-quick-revision)
- [References](#references)

## 1. The idea in simple words

Think of a smart meter that shows which room in the house uses the most power. It doesn't list every device, but it tells you where to look.

## 2. What can it show?

It can cover one account or your whole AWS Organization.

| Question | Metric to look at | Tier |
|---|---|---|
| Which buckets are the biggest? | Total storage, object count | Free |
| Are old versions wasting money? | Noncurrent version bytes | Free |
| Are unfinished uploads wasting money? | Incomplete multipart upload bytes | Free |
| Which data isn't encrypted? | Unencrypted bytes | Free |
| Which buckets have versioning on? | Versioning-enabled bucket count | Free |
| Which buckets have **no lifecycle rules**? | Total buckets without lifecycle rules | **Advanced** |
| Which buckets are used the most? | All requests, GET requests | **Advanced** |
| Where are 403 errors happening? | 403 Forbidden error count | **Advanced** |

## 3. Free or advanced?

| | Free metrics | Advanced metrics (paid) |
|---|---|---|
| History you can see | 14 days | 15 months |
| Detail | Down to bucket level | Also prefix (folder) level |
| Usage, versions, unfinished uploads, encryption | Yes | Yes |
| Lifecycle rule counts | No | Yes |
| Requests and error codes | No | Yes |
| Performance metrics | No | Yes |
| Recommendations | No | Yes |
| Send metrics to CloudWatch | No | Yes |
| Export reports to a bucket | Yes | Yes |

> **Cost of advanced metrics:** AWS announced $0.20 per million objects per month for the first 25 billion objects, starting January 2023. At that price, 50 million objects cost about $10 per month. Check the [S3 pricing page](https://aws.amazon.com/s3/pricing/) before turning it on.

## 4. Rules to remember

- Every account already has a free dashboard called **`default-account-dashboard`**. You can't delete it, but you can disable it.
- Metrics update **daily**, so it isn't for live monitoring.
- You choose a **home Region** for each new dashboard, and can't change it later. The dashboard can still show buckets in other Regions.
- To see the whole organization, the **management account** must first turn on trusted access for Storage Lens.
- Storage Lens only **shows** problems. To fix them, use lifecycle rules, encryption settings and so on.

## 5. How to use it

1. Open **S3 > Storage Lens > Dashboards** in the console.
2. Open `default-account-dashboard`.
3. Sort the buckets by total storage to find the biggest ones.
4. Look at noncurrent version bytes and incomplete multipart upload bytes.
5. Fix what you find with a [lifecycle rule](s3-lifecycle.md).

> AWS suggests that if noncurrent versions are more than 10% of your storage, you may be keeping too many old versions.

## 6. Storage Lens or Inventory?

| | Storage Lens | Inventory |
|---|---|---|
| Answers | **Where** is my storage growing? | **Which files** do I have? |
| Shows | Totals and trends | One line for each file |
| Covers | All buckets, or the whole organization | One bucket at a time |
| Looks like | A dashboard with charts | A CSV, ORC or Parquet file |

They work well together: Storage Lens finds the bucket, then Inventory finds the files.

## 7. Production example

Your company has 200 buckets, and the S3 bill keeps growing:

1. Storage Lens shows **8 TB of unfinished uploads** in one bucket. This metric is free.
2. The team adds a lifecycle rule that removes unfinished uploads after 7 days.
3. A few days later, the dashboard shows the storage going down.

The part of the lifecycle rule that does this:

```json
{
  "ID": "clean-unfinished-uploads",
  "Status": "Enabled",
  "Filter": {
    "Prefix": ""
  },
  "AbortIncompleteMultipartUpload": {
    "DaysAfterInitiation": 7
  }
}
```

An empty prefix means the whole bucket. Add this rule to the bucket's existing rules, because applying a new lifecycle file replaces the old one. See [s3-lifecycle.md](s3-lifecycle.md).

## 8. Quick revision

- **Storage Lens** answers: where is my storage growing, and where can I save?
- **Free:** 14 days, bucket level, usage metrics.
- **Advanced:** 15 months, prefix level, requests, lifecycle rule counts and recommendations.
- **Daily** updates, not live.
- **Storage Lens** finds the bucket, and **Inventory** finds the files.

## References

- [Understanding S3 Storage Lens](https://docs.aws.amazon.com/AmazonS3/latest/userguide/storage_lens_basics_metrics_recommendations.html)
- [Metrics glossary, with free and advanced tiers](https://docs.aws.amazon.com/AmazonS3/latest/userguide/storage_lens_metrics_glossary.html)
- [Using Storage Lens to save money](https://docs.aws.amazon.com/AmazonS3/latest/userguide/storage-lens-optimize-storage.html)
- [Advanced metrics price announcement](https://aws.amazon.com/about-aws/whats-new/2023/01/amazon-s3-storage-lens-tiered-pricing-cost-effective-monitoring-scale/)
