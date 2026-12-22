# Amazon S3 (Simple Storage Service)

Amazon S3 is an online store for files of any kind and any quantity. You upload and download files over the internet, and AWS manages the disks.

## Contents

- [1. The three storage types](#1-the-three-storage-types)
- [2. What is an object?](#2-what-is-an-object)
- [3. What data can S3 store?](#3-what-data-can-s3-store)
- [4. Why S3 came and what it solves](#4-why-s3-came-and-what-it-solves)
- [5. Types of objects: storage classes](#5-types-of-objects-storage-classes)
- [6. Production use cases](#6-production-use-cases)
- [7. Storage performance parameters](#7-storage-performance-parameters)
- [8. Performance comparison of storage types](#8-performance-comparison-of-storage-types)
- [9. How to access each storage type](#9-how-to-access-each-storage-type)
- [10. Quick revision](#10-quick-revision)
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

## 7. Storage performance parameters

| Parameter | Question it answers | Highway toll example | Measured in | Matters most for |
|---|---|---|---|---|
| **IOPS** | How many operations per second? | Vehicles passing per second | Operations/second | Many small reads and writes, such as a database |
| **Throughput** | How much data per second? | Total goods carried per second | MB/s or Gbps | Large files: videos, backups, logs |
| **Latency** | How long does one request wait? | Time one vehicle waits | Milliseconds (ms) | Anything a user waits for, such as payments |

IOPS means Input/Output Operations Per Second.

### How they connect

**Throughput = IOPS × size of each operation**

- 3,000 IOPS × 16 KB = about 48 MB/s
- 3,000 IOPS × 4 KB = about 12 MB/s

The IOPS are the same, but the throughput is very different, so look at both.

### Aggregate throughput

One connection might give about 250 Mbps. Many connections running in parallel add up, for example to about 10 Gbps with 40 connections. This total is called **aggregate throughput**. These are example numbers, not S3 limits.

To get high speed from S3, split a large file into parts and transfer them together (**multipart upload**). The AWS CLI does this automatically for large files.

> **Watch the units:** Mbps is mega**bits** and MB/s is mega**bytes**. Divide by 8, so 250 Mbps is about 31 MB/s.

### EBS compared with S3

| | EBS (gp3 disk) | S3 Standard |
|---|---|---|
| Latency | Very low, around a few ms or less | Around 100-200 ms for small objects |
| Operations | 3,000 IOPS included, can be increased | At least 3,500 writes and 11,000 reads per second per prefix |
| Throughput | 125 MiB/s included, can be increased | Very high when requests run in parallel |
| Good fit | Databases | Large files and many users |

A **prefix** is the first part of the key, such as `invoices/2026/`.

### Production problems

| Problem | Likely cause | What to do |
|---|---|---|
| Database is slow at peak time | The disk may have hit its IOPS limit | Check the volume's read/write operations and queue length in CloudWatch, then raise the IOPS |
| Nightly backup takes too long | Throughput | Upload in parallel parts |
| Images load slowly for distant users | Latency | Put CloudFront in front of S3 |

## 8. Performance comparison of storage types

```text
Throughput
(higher is better)
  ^
  |                                Object (S3)
  |
  |                File (EFS, FSx)
  |
  |  Block (EBS)
  +----------------------------------------------> Latency
                                                   (further right is slower)
```

| Storage | Latency | Total throughput | Think of it as | Why |
|---|---|---|---|---|
| **Block** | Lowest | Lowest of the three | A motorbike: leaves at once, carries little | Attached to normally one server, whose limits cap the throughput |
| **File** | Middle | Middle | A van: carries more, for several people | Shared over a network, which adds some delay |
| **Object** | Highest | Highest | A cargo train: slow to start, moves a huge load | Every request is an HTTPS call, but thousands can run together |

### Which one to choose

| Need | Choose | Why |
|---|---|---|
| MySQL or PostgreSQL database | Block | Many tiny reads and writes need quick replies |
| Uploads folder shared by 5 web servers | File | All servers see the same files |
| Videos, backups, logs, analytics data | Object | Large data, where a small starting delay is fine |

- This is a general picture, not exact numbers. For example, FSx for Lustre is file storage with very high throughput, and S3 Express One Zone has much lower latency than S3 Standard.
- S3's high throughput comes from many parallel requests. A single request is not especially fast.

## 9. How to access each storage type

| | EBS (block) | EFS / FSx (file) | S3 (object) |
|---|---|---|---|
| How | Attach as a disk | Mount over the network | HTTPS API or URL |
| Who can use it | Normally one server | Many servers and containers together | Any permitted app, user or browser |
| Where from | Same Availability Zone (AZ) only | Several AZs | Anywhere |
| Looks like | A local disk, `/dev/xvdf` | A shared folder, `/mnt/shared` | `s3://my-bucket/photo.jpg` |

```text
AWS Region
  AZ 1                 AZ 2                 AZ 3
  EC2 + own EBS        EC2 + own EBS        EC2 + own EBS
      |                    |                    |
      +------ mount -------+------ mount -------+---- EFS (shared by all)

  S3 bucket  <--- HTTPS ---  EC2 servers, web browsers, any permitted app
```

### Commands

> **Warning:** `mkfs` erases everything on the disk. Run it only once, on a new empty volume. Check the device name with `lsblk` first, because it can differ (for example `/dev/nvme1n1`).

```bash
# EBS: after attaching, format a NEW EMPTY disk once, then mount it
lsblk
sudo mkfs -t xfs /dev/xvdf
sudo mkdir -p /data
sudo mount /dev/xvdf /data

# EFS: mount the same file system on every server
# (needs the amazon-efs-utils package)
sudo mkdir -p /mnt/shared
sudo mount -t efs fs-12345678:/ /mnt/shared

# S3: nothing to mount
aws s3 cp photo.jpg s3://my-bucket/photo.jpg
```

### Production example: a shopping website in 3 AZs

- Each server's operating system runs on its own **EBS** volume.
- All servers read the same shared folder on **EFS**, so any server can handle any customer.
- Product images are in **S3**, and browsers load them directly without loading the servers.

### Common problems

| Problem | What to do |
|---|---|
| An EBS volume can't attach to a server in another AZ | Take a snapshot and create a new volume from it in that AZ |
| An EFS mount hangs | Check that the security group allows NFS on port 2049 |
| S3 returns `403 Access Denied` | Check the IAM permissions and bucket policy. Buckets are private by default, so a browser needs CloudFront or a temporary **presigned URL** |

### The same idea in Kubernetes and Azure

| Storage type | AWS | Azure | Usual Kubernetes access mode |
|---|---|---|---|
| Block | EBS | Azure Disk | `ReadWriteOnce` (one node) |
| File | EFS | Azure Files | `ReadWriteMany` (many nodes) |
| Object | S3 | Azure Blob Storage | Normally used through its API, not as a volume |

## 10. Quick revision

- **S3** is object storage, used through an API or URL.
- **Bucket** is the container, **object** is the file plus its details, and **key** is its name.
- **Block** is for disks, **file** is for shared folders, and **object** is for images, backups and logs.
- **Storage class** controls cost, retrieval speed and number of zones.
- **Lifecycle rule** moves or deletes old objects automatically.
- **IOPS** is how many, **throughput** is how much, and **latency** is how long.
- **Block** gives quick replies, **file** is for sharing, and **object** is for huge amounts of data.
- **Attach** EBS, **mount** EFS, **call** S3.

## References

- [What is Amazon S3?](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Welcome.html)
- [Amazon S3 objects overview](https://docs.aws.amazon.com/AmazonS3/latest/userguide/UsingObjects.html)
- [Amazon S3 storage classes](https://docs.aws.amazon.com/AmazonS3/latest/userguide/storage-class-intro.html)
- [Optimizing Amazon S3 performance](https://docs.aws.amazon.com/AmazonS3/latest/userguide/optimizing-performance.html)
- [Amazon EBS gp2 and gp3 comparison](https://docs.aws.amazon.com/emr/latest/ManagementGuide/emr-plan-storage-compare-volume-types.html)
- [Mounting EFS on EC2 Linux](https://docs.aws.amazon.com/efs/latest/ug/mounting-fs-mount-helper-ec2-linux.html)
- [Attaching an EBS volume](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-attaching-volume.html)
