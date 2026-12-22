# Amazon S3 (Simple Storage Service)

Amazon S3 is an online store for files of any kind and any quantity. You upload and download files over the internet, and AWS manages the disks.

## Contents

- [1. The three storage types](#1-the-three-storage-types)
- [2. What is an object?](#2-what-is-an-object)
- [3. What data can S3 store?](#3-what-data-can-s3-store)
- [4. Why S3 came and what it solves](#4-why-s3-came-and-what-it-solves)
- [5. Types of objects: storage classes](#5-types-of-objects-storage-classes)
- [6. Production use cases](#6-production-use-cases)
- [7. Quick revision](#7-quick-revision)
- [References](#references)

## 1. The three storage types

| | Block | File | Object |
|---|---|---|---|
| Think of it as | A hard disk attached to your computer | A shared office folder | A coat check: hand over an item, get it back with a tag |
| How data is kept | Small fixed-size blocks | Files inside folders | Whole file + unique name + details |
| How you use it | Attach it to a server | Mount it on many servers | Call an API or URL |
| Changing data | Edit a small part | Edit a small part | Usually re-upload the whole object |
| Best for | Databases, OS disks | Files shared by servers | Images, backups, logs |
| AWS service | EBS, EC2 instance store | EFS, FSx | **S3** |

## 2. What is an object?

An object is one file plus its information. Objects are kept in a container called a **bucket**.

| Part | Meaning | Example |
|---|---|---|
| Key | The object's name | `invoices/2026/dec/1001.pdf` |
| Value (data) | The file content | The PDF itself |
| Metadata | Details about the file | Size, type, upload date |

```text
Bucket: my-company-files
└── Object
    ├── Key:      invoices/2026/dec/1001.pdf
    ├── Value:    the PDF content
    └── Metadata: size, type, upload date
```

- By default, S3 has no real folders. `invoices/2026/dec/` is just part of the key.
- One object can be up to 50 TB.
- Objects are private by default.

## 3. What data can S3 store?

Any file: images, videos, PDFs, logs, backups, CSV and JSON data, and website files.

> **Do not use S3 as** an operating system disk or as the live disk of a database such as MySQL. Use block storage (EBS) for those.

## 4. Why S3 came and what it solves

Before S3 launched in 2006, companies usually bought and managed their own storage servers.

| Old problem | With S3 |
|---|---|
| Disks fill up | Practically unlimited space |
| You pay for disks upfront | You pay for what you use |
| A disk fails and data is lost | Most classes keep data across at least 3 Availability Zones, and S3 is designed for 99.999999999% (11 nines) durability |
| Files are stuck on one server | Any permitted app can reach them |

## 5. Types of objects: storage classes

Objects do not have fixed types. Each object has a **storage class**, chosen by how often you read it and how quickly you need it.

| Storage class | Use it for | Time to get data | Zones | Minimum storage charge |
|---|---|---|---|---|
| Standard | Data used often | Milliseconds | 3 or more | None |
| Intelligent-Tiering | Unknown or changing usage; AWS moves data to save cost | Milliseconds (optional archive tiers are slower) | 3 or more | None |
| Express One Zone | Apps that need the fastest access | Single-digit milliseconds | 1 | None |
| Standard-IA | Data rarely used, but needed quickly | Milliseconds | 3 or more | 30 days |
| One Zone-IA | Rarely used data that you can recreate | Milliseconds | 1 | 30 days |
| Glacier Instant Retrieval | Archives needed immediately | Milliseconds | 3 or more | 90 days |
| Glacier Flexible Retrieval | Archives that can wait | Minutes to hours | 3 or more | 90 days |
| Glacier Deep Archive | Long-term archives at the lowest cost | Hours | 3 or more | 180 days |

- **IA** means Infrequent Access.
- **Minimum storage charge** means that if you delete an object earlier, you still pay for that many days.
- **S3 on Outposts** is a separate option for data that must stay in your own data center. It works only with buckets on AWS Outposts hardware.

## 6. Production use cases

| Use case | How S3 is used |
|---|---|
| Food delivery app | Menu photos are in S3 and reach customers through CloudFront (a CDN). The database stores only each photo's key. |
| Database backups | A nightly backup goes to S3, moves to Glacier after 30 days, and is deleted after a year. A **lifecycle rule** does this automatically. |
| Application logs | Servers send logs to S3, so the logs survive if a server is deleted. |
| DevOps | Jenkins build files and Terraform state are often kept in S3. |

### One application using all three storage types

| Need | Storage type | AWS service |
|---|---|---|
| Database disk | Block | EBS |
| Files shared between servers | File | EFS |
| Customer uploads | Object | S3 |

The Azure equivalent of S3 is **Azure Blob Storage**.

## 7. Quick revision

- **S3** is object storage, used through an API or URL.
- **Bucket** is the container, **object** is the file plus its details, and **key** is its name.
- **Block** is for disks, **file** is for shared folders, and **object** is for images, backups and logs.
- **Storage class** controls cost, retrieval speed and number of zones.
- **Lifecycle rule** moves or deletes old objects automatically.

## References

- [What is Amazon S3?](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Welcome.html)
- [Amazon S3 objects overview](https://docs.aws.amazon.com/AmazonS3/latest/userguide/UsingObjects.html)
- [Amazon S3 storage classes](https://docs.aws.amazon.com/AmazonS3/latest/userguide/storage-class-intro.html)
