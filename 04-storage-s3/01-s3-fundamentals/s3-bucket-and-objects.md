# S3 Bucket and Objects

A **bucket** is the container you create in Amazon S3. An **object** is each file you put in it, together with its details.

For the basics of S3, see [amazon-s3.md](amazon-s3.md).

## Contents

- [1. Amazon S3 in short](#1-amazon-s3-in-short)
- [2. Bucket](#2-bucket)
- [3. Bucket types](#3-bucket-types)
- [4. Object](#4-object)
- [5. How to address an object](#5-how-to-address-an-object)
- [6. Production examples](#6-production-examples)
- [7. Quick revision](#7-quick-revision)

## 1. Amazon S3 in short

- Launched in 2006, it is one of the earliest AWS services.
- It is web-based object storage with practically unlimited space.
- It is designed for 99.999999999% (11 nines) durability.
- Common uses are enterprise applications, data lakes, media storage, backup and archive, big data analytics, and static websites.

## 2. Bucket

You need a bucket before you can store anything in S3.

| Rule | Simple meaning |
|---|---|
| Regional | Data stays in the Region you choose, such as Mumbai (`ap-south-1`), unless you copy it elsewhere |
| Globally unique name | Like an email address: if someone has taken it, choose another |
| Private by default | Nobody outside gets in until you allow it |

Example bucket name: `awswithsandeep`

## 3. Bucket types

| Type | Use it for |
|---|---|
| **General purpose** | Almost everything. This is the most common type, so start here |
| **Directory** | High-performance work that needs very low latency |
| **Table** | Analytics tables in Apache Iceberg format |
| **Vector** | AI search data (vector embeddings) for ML and LLM applications |

## 4. Object

Think of an object as a courier parcel.

| Part | Parcel example | What it is | S3 example |
|---|---|---|---|
| **Key** | Address | The name that identifies the object in the bucket | `section5/s3-overview.pdf` |
| **Data** | Contents | The file itself | The PDF |
| **Metadata** | Label | Name-value details stored with the object | Size, date, `format=json` |
| **Version ID** | Edition number | Identifies one version of the object when versioning is on | Old copies are kept |
| **ACL** | Who may open it | Access control for a single object | Older method; prefer IAM and bucket policies |
| **Tags** | Coloured stickers | Key-value pairs for cost, access and lifecycle rules | `team=finance` |
| **ETag** | Seal | A value S3 generates that changes when the content changes | Often MD5, but not always, such as for multipart uploads |

### Two kinds of metadata

| Kind | Who sets it | Example |
|---|---|---|
| System metadata | Mostly S3 | Creation time, size, storage class |
| User-defined metadata | You | `format=json` |

## 5. How to address an object

| Name | Used by | Example |
|---|---|---|
| Bucket | | `awswithsandeep` |
| Key | | `section5/s3-overview.pdf` |
| URI | AWS CLI | `s3://awswithsandeep/section5/s3-overview.pdf` |
| URL | Browsers and apps | `https://awswithsandeep.s3.ap-south-1.amazonaws.com/section5/s3-overview.pdf` |

```text
https://awswithsandeep.s3.ap-south-1.amazonaws.com/section5/s3-overview.pdf
        └── bucket ──┘    └─ Region ─┘             └──────── key ─────────┘
```

- The key appears only once in the URL, exactly as it is stored.
- The plain URL returns "Access Denied" while the object is private.

## 6. Production examples

- **Separate buckets for dev and prod**, so a test can't damage live data.
- **Versioning on important buckets**, so an overwritten file can be recovered.
- **Data lake:** sales, app and log data in one place for analytics.
- **Static website:** HTML, CSS and images served through CloudFront.

## 7. Quick revision

- **Bucket** is the container. It is regional, has a globally unique name, and is private by default.
- **Object** is the file plus its key, metadata, version ID, ACL, tags and ETag.
- **General purpose** is the bucket type for almost everything.
- **URI** starts with `s3://` and is for the AWS CLI. **URL** starts with `https://` and is for browsers.
