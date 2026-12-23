# S3 Additional Features

These five features solve everyday S3 jobs: changing millions of files, hosting a website, sharing a private file, letting another website use your files, and choosing who pays for downloads.

Related notes: [s3-inventory.md](s3-inventory.md), [s3-security.md](s3-security.md), [s3-performance-optimization.md](s3-performance-optimization.md)

## Contents

- [1. Which feature solves which problem?](#1-which-feature-solves-which-problem)
- [2. S3 Batch Operations](#2-s3-batch-operations)
- [3. Static website hosting](#3-static-website-hosting)
- [4. Presigned URL](#4-presigned-url)
- [5. CORS](#5-cors)
- [6. Requester Pays](#6-requester-pays)
- [7. Production example: an invoice app](#7-production-example-an-invoice-app)
- [8. Common problems](#8-common-problems)
- [9. Quick revision](#9-quick-revision)
- [References](#references)

## 1. Which feature solves which problem?

| Problem | Use | Think of it as |
|---|---|---|
| Change millions of files | **Batch Operations** | One instruction for a whole warehouse |
| Host a simple website | **Static website hosting** | A printed menu, not a chef |
| Share one private file for a short time | **Presigned URL** | A temporary visitor pass |
| Let a website on another address use your files | **CORS** | A guest list the browser checks |
| Make the downloader pay | **Requester Pays** | The caller pays for the call |

## 2. S3 Batch Operations

You give S3 a list of files and **one** action. S3 does the work, retries failures and reports the result.

```text
Select objects --> Select one operation --> Start the job --> Monitor --> Read the report
```

### Step 1: select objects

The list of files is called a **manifest**. You can get it in three ways:

| Manifest | Note |
|---|---|
| S3 Inventory report | Must be in **CSV** format |
| Your own CSV file | Each row has the bucket, the key, and optionally the version ID |
| Let S3 build the list | Filter by name, date, size, storage class, encryption or replication status |

### Step 2: select one operation

| Operation | Example |
|---|---|
| Copy objects (up to 5 GB each) | Copy files to another bucket or storage class |
| **Replace** all object tags | Set `type=invoice` on every file |
| Delete all object tags | Remove old tags |
| Replace ACL | Change old ACL permissions |
| Restore objects | Bring files back from Glacier |
| Object Lock retention or legal hold | Protect records |
| Update object encryption | Change the encryption of existing files |
| Compute checksums | Check that files aren't damaged |
| Batch Replication | Copy files that existed before the replication rule |
| Invoke a Lambda function | Run your own code on each file |

> **Tags are replaced, not added.** The new tags **remove all existing tags** on each file. To keep the old tags, include them in the new set, or use a Lambda function that reads the old tags first.

> **There is no "delete objects" action.** To delete many files, use a [lifecycle rule](s3-lifecycle.md).

### Step 3: start and monitor

- The job needs an **IAM role** with permission for the operation, the manifest and the report.
- Jobs made in the console wait for you to **confirm** them before they run.
- Turn on the **completion report** to see which files failed.
- For a copy job, create it in the **destination** bucket's Region.

### Cost

| Item | Price |
|---|---|
| Each job | $0.25 |
| Each million files | $1.00 |

Example: a job on 10 million files costs $10.25, plus the normal request charges. S3 also charges if it builds the manifest for you. Prices are from the [S3 pricing page](https://aws.amazon.com/s3/pricing/) in December 2026.

> **Test first.** Run the job on a small list of files, because one wrong setting changes every file in the manifest.

## 3. Static website hosting

S3 can serve HTML, CSS, JavaScript and images. It can't run server code such as Java or PHP.

| | S3 website endpoint | S3 with CloudFront |
|---|---|---|
| HTTPS | **No**, HTTP only | Yes |
| Bucket | Must be public | Can stay private |
| Speed for users far away | Slower | Fast, because files are cached |
| Use it for | Learning and tests | **Production** |

The website address looks like this (some Regions use a dash before the Region name):

```text
http://awswithsandeep.s3-website.ap-south-1.amazonaws.com
```

```bash
# Turn on website hosting
aws s3 website s3://awswithsandeep/ \
  --index-document index.html --error-document error.html
```

- For production, keep **Block Public Access on** and use CloudFront with **OAC**. See [s3-performance-optimization.md](s3-performance-optimization.md) for the policy. In this setup, use the normal bucket address as the origin. You don't need to turn on website hosting.
- AWS also recommends **AWS Amplify Hosting**, which sets up the CDN and HTTPS for you.

## 4. Presigned URL

A presigned URL is a link that lets someone download or upload one private file for a limited time, without an AWS account.

```bash
# A download link that works for 15 minutes (900 seconds)
aws s3 presign s3://awswithsandeep/invoice.pdf --expires-in 900
```

This command makes **download** links. For **upload** links, use an AWS SDK in your app.

### How long can it last?

| Made with | Maximum time |
|---|---|
| S3 console | 12 hours |
| CLI or SDK, with an IAM user's keys | 7 days |
| Temporary credentials (IAM role, STS) | Until those credentials expire, even if you ask for longer |

### Rules to remember

- **Anyone with the link can use it**, as many times as they like, until it expires. Keep the time short.
- The link can do only what its **creator** is allowed to do.
- If the creator's credentials are deleted or turned off, the link stops working.
- S3 checks the time when the download **starts**. A large download that has already started will continue.
- With an upload link, a file with the same name is **replaced**. Turn on versioning to keep the old one.

## 5. CORS

**CORS** means Cross-Origin Resource Sharing. An **origin** is a website address, such as `https://app.example.com`.

Your site `https://app.example.com` loads a file from S3 with JavaScript. The browser blocks it unless the bucket's CORS rules allow that site.

Save this as `cors.json`:

```json
{
  "CORSRules": [
    {
      "AllowedOrigins": ["https://app.example.com"],
      "AllowedMethods": ["GET", "PUT"],
      "AllowedHeaders": ["*"],
      "ExposeHeaders": ["ETag"],
      "MaxAgeSeconds": 3000
    }
  ]
}
```

```bash
# This replaces any CORS rules already on the bucket
aws s3api put-bucket-cors --bucket awswithsandeep --cors-configuration file://cors.json
```

In the **S3 console**, paste only the list, from `[` to `]`, without `"CORSRules"`.

| Setting | Meaning |
|---|---|
| `AllowedOrigins` | Which websites can use the bucket |
| `AllowedMethods` | `GET`, `PUT`, `POST`, `DELETE` or `HEAD` |
| `AllowedHeaders` | Which request headers the browser can send |
| `ExposeHeaders` | Which response headers your JavaScript can read |
| `MaxAgeSeconds` | How long the browser remembers the answer |

> **CORS doesn't give access to files.** Bucket policies and permissions still apply. CORS is also checked only by browsers, so it doesn't stop tools like `curl`.

## 6. Requester Pays

| Cost | Who pays? |
|---|---|
| Storage | Bucket owner |
| Requests and downloads | The person requesting |
| Glacier retrieval, when a requester restores a file | Request: the requester. Retrieval: the bucket owner |

It suits large datasets that you share with other companies.

```bash
# Bucket owner: turn it on
aws s3api put-bucket-request-payment --bucket awswithsandeep \
  --request-payment-configuration Payer=Requester

# Requester: agree to pay when downloading
aws s3api get-object --bucket awswithsandeep --key data.csv \
  --request-payer requester data.csv
```

- Requesters must **sign in to AWS**. Anonymous access isn't allowed.
- Requesters still need **permission** to read the files.
- It **doesn't work** with S3 website endpoints, or as the destination for server access logs.
- If the requester uses an IAM role, the account that **owns the role** pays.

## 7. Production example: an invoice app

1. The website runs on **S3 with CloudFront**.
2. Customers download invoices with a **presigned URL** that works for 15 minutes.
3. **CORS** allows only your website to upload from the browser.
4. **Batch Operations** sets the tag `type=invoice` on 10 million old files. The team first checks whether the files already have tags, because the job replaces them.

## 8. Common problems

| Problem | What to check |
|---|---|
| Old tags disappeared after a batch job | "Replace all object tags" removes existing tags |
| Batch copy fails for some files | Are they larger than 5 GB, or still archived in Glacier? |
| Website returns `403 Access Denied` | Are the files public? Is Block Public Access on? Is Requester Pays on? |
| Website doesn't open with `https://` | S3 website endpoints support HTTP only. Use CloudFront |
| Presigned URL stops working early | Was it made with temporary credentials that expired? |
| Browser shows a CORS error | Does `AllowedOrigins` match exactly, including `https://`, with no `/` at the end? Is the method allowed? |
| Requester Pays download returns `403` | Did the requester add `--request-payer requester`? |

## 9. Quick revision

- **Batch Operations:** one action on millions of files. Tags are replaced, not added.
- **Static website:** HTTP only. Use CloudFront for HTTPS.
- **Presigned URL:** temporary access to one file, for 7 days at most.
- **CORS:** a browser rule, not a permission.
- **Requester Pays:** the owner pays for storage, and the requester pays for requests and downloads.

## References

- [Batch Operations](https://docs.aws.amazon.com/AmazonS3/latest/userguide/batch-ops.html) and its [supported operations](https://docs.aws.amazon.com/AmazonS3/latest/userguide/batch-ops-operations.html)
- [Replace all object tags](https://docs.aws.amazon.com/AmazonS3/latest/userguide/batch-ops-put-object-tagging.html)
- [Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html)
- [Presigned URLs](https://docs.aws.amazon.com/AmazonS3/latest/userguide/using-presigned-url.html)
- [CORS](https://docs.aws.amazon.com/AmazonS3/latest/userguide/enabling-cors-examples.html)
- [Requester Pays](https://docs.aws.amazon.com/AmazonS3/latest/userguide/RequesterPaysBuckets.html)
