# S3 Storage Classes

Storage classes are like price plans for your objects. The less often you read the data, the cheaper it is to store. In return, you pay more to read it, and the coldest classes make you wait.

Related notes: [amazon-s3.md](amazon-s3.md), [s3-bucket-and-objects.md](s3-bucket-and-objects.md), [s3-uri-url-arn-etag.md](s3-uri-url-arn-etag.md)

## Contents

- [1. The classes in simple words](#1-the-classes-in-simple-words)
- [2. Storage cost](#2-storage-cost)
- [3. Retrieval time and cost](#3-retrieval-time-and-cost)
- [4. Durability and availability](#4-durability-and-availability)
- [5. How to choose](#5-how-to-choose)
- [6. Production example: application logs](#6-production-example-application-logs)
- [7. Common mistakes](#7-common-mistakes)
- [8. Quick revision](#8-quick-revision)
- [References](#references)

## 1. The classes in simple words

| Group | Class | Think of things at home | Use cases |
|---|---|---|---|
| Used often | **Standard** | On your desk, used daily | Common apps, mobile and gaming apps, media content |
| Moves automatically | **Intelligent-Tiering** | A helper who moves things for you | Unknown or changing usage, data lakes, analytics |
| Used sometimes | **Standard-IA** | In the cupboard | Hot backups, disaster recovery data, older media and logs |
| Used sometimes | **One Zone-IA** | In a cupboard in just one house | Second backup copies, data you can recreate |
| Archive | **Glacier Instant Retrieval** | In a warehouse, but brought back at once | Data read a few times a year, but needed immediately |
| Archive | **Glacier Flexible Retrieval** | In a warehouse, takes minutes to hours | Backups and archives that can wait |
| Archive | **Glacier Deep Archive** | In a faraway warehouse, takes hours | Long-term records for regulation and compliance |

**IA** means Infrequent Access.

## 2. Storage cost

> These are the course slides' prices for the N. Virginia Region, first pricing tier. Prices vary by Region and change over time, so check the [AWS pricing page](https://aws.amazon.com/s3/pricing/) before planning costs.

| Class | Per GB per month | 1,000 GB per month | Minimum storage charge |
|---|---|---|---|
| Standard | $0.023 | $23.00 | None |
| Intelligent-Tiering | Depends on the tier | Depends on the tier, plus $2.50 per million objects for monitoring | None |
| Standard-IA | $0.0125 | $12.50 | 30 days |
| One Zone-IA | $0.01 | $10.00 | 30 days |
| Glacier Instant Retrieval | $0.004 | $4.00 | 90 days |
| Glacier Flexible Retrieval | $0.0036 | $3.60 | 90 days |
| Glacier Deep Archive | $0.00099 | $0.99 | 180 days |

**Minimum storage charge:** if you delete a Deep Archive file after 10 days, you still pay for 180 days.

## 3. Retrieval time and cost

| Class | Time to read | Fee to read |
|---|---|---|
| Standard | Milliseconds | No |
| Intelligent-Tiering | Milliseconds (optional archive tiers take longer) | No |
| Standard-IA | Milliseconds | Per GB |
| One Zone-IA | Milliseconds | Per GB |
| Glacier Instant Retrieval | Milliseconds | Per GB |
| Glacier Flexible Retrieval | Minutes to hours | Per GB, but bulk is free |
| Glacier Deep Archive | Hours | Per GB |

Glacier Flexible Retrieval and Deep Archive objects must be **restored** before you can read them. You choose the speed:

| Restore option | Glacier Flexible Retrieval | Glacier Deep Archive |
|---|---|---|
| Expedited | 1-5 minutes | Not available |
| Standard | 3-5 hours | Within 12 hours |
| Bulk | 5-12 hours | Within 48 hours |

> "Milliseconds" here often means around 100-200 ms for small objects. Single-digit millisecond speed belongs to **S3 Express One Zone**, a separate class for apps that need the fastest access.

## 4. Durability and availability

- **Durability:** will my data be lost?
- **Availability:** can I reach it right now?

All these classes are designed for 99.999999999% (11 nines) durability.

| Class | Availability (designed for) | Availability SLA | Availability Zones |
|---|---|---|---|
| Standard | 99.99% | 99.9% | 3 or more |
| Intelligent-Tiering | 99.9% | 99% | 3 or more |
| Standard-IA | 99.9% | 99% | 3 or more |
| One Zone-IA | 99.5% | 99% | **1** |
| Glacier Instant Retrieval | 99.9% | 99% | 3 or more |
| Glacier Flexible Retrieval | 99.99% (after restore) | 99.9% | 3 or more |
| Glacier Deep Archive | 99.99% (after restore) | 99.9% | 3 or more |

> One Zone-IA can lose data if its Availability Zone is destroyed, so use it only for data you can recreate.

## 5. How to choose

| How you use the data | Choose |
|---|---|
| Read often | Standard |
| Don't know, or it keeps changing | Intelligent-Tiering |
| Read about once a month, needed quickly | Standard-IA, or One Zone-IA if you can recreate it |
| Read about once a quarter, needed quickly | Glacier Instant Retrieval |
| Read once or twice a year, can wait | Glacier Flexible Retrieval |
| Kept for legal reasons, almost never read | Glacier Deep Archive |

To choose a class when you upload:

```bash
aws s3 cp backup.zip s3://awswithsandeep/backups/ --storage-class STANDARD_IA
```

If you don't choose one, S3 uses Standard.

## 6. Production example: application logs

| Age of the log | Class |
|---|---|
| 0-30 days | Standard, for debugging |
| 30-90 days | Standard-IA |
| 90-365 days | Glacier Flexible Retrieval |
| 1-7 years | Glacier Deep Archive, for audits |
| After 7 years | Deleted |

A **lifecycle rule** does all of this automatically.

## 7. Common mistakes

| Mistake | Why it hurts |
|---|---|
| Moving millions of tiny files to a colder class | Each move costs a request, and the IA classes and Glacier Instant Retrieval bill at least 128 KB per object |
| Putting often-read data in IA | Reading fees can cancel the savings |
| Keeping urgent backups in Deep Archive | A restore can take up to 12 hours, or up to 48 hours with bulk |

## 8. Quick revision

- **Standard** is for daily use, and **Intelligent-Tiering** is for when you don't know.
- **Standard-IA** is for sometimes, and **One Zone-IA** is for sometimes and can be recreated.
- **Glacier Instant** is a fast archive, **Glacier Flexible** takes minutes to hours, and **Deep Archive** is the cheapest and slowest.
- **Colder class** means cheaper to store, but costlier to read.
- **Minimum charge** is 30 days for IA, 90 for Glacier Instant and Flexible, and 180 for Deep Archive.

## References

- [Amazon S3 storage classes](https://aws.amazon.com/s3/storage-classes/)
- [S3 storage classes user guide](https://docs.aws.amazon.com/AmazonS3/latest/userguide/storage-class-intro.html)
- [Amazon S3 pricing](https://aws.amazon.com/s3/pricing/)
