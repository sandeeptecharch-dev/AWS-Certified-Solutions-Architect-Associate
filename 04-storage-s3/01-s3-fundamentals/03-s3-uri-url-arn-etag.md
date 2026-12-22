# S3 URI, URL, ARN and ETag

After you upload an object, S3 shows its URI, URL, ARN and ETag. The **URI**, **URL** and **ARN** are three ways to point to the same object, each for a different use. The **ETag** is different: it identifies the object's content, like a fingerprint.

Related notes: [amazon-s3.md](amazon-s3.md), [s3-bucket-and-objects.md](s3-bucket-and-objects.md)

## Contents

- [1. Comparison](#1-comparison)
- [2. S3 URI: use it in commands](#2-s3-uri-use-it-in-commands)
- [3. Object URL: open it in a browser](#3-object-url-open-it-in-a-browser)
- [4. ARN: use it in policies](#4-arn-use-it-in-policies)
- [5. ETag: detect changes](#5-etag-detect-changes)
- [6. Production examples](#6-production-examples)
- [7. Quick revision](#7-quick-revision)

## 1. Comparison

These examples use the file `section5/s3-overview.pdf` in the bucket `awswithsandeep`.

| | Example | Who uses it | Think of a person |
|---|---|---|---|
| **S3 URI** | `s3://awswithsandeep/section5/s3-overview.pdf` | AWS CLI and many AWS services | The name colleagues use inside the office |
| **Object URL** | `https://awswithsandeep.s3.ap-south-1.amazonaws.com/section5/s3-overview.pdf` | Browsers and apps | The full postal address anyone can try to visit |
| **ARN** | `arn:aws:s3:::awswithsandeep/section5/s3-overview.pdf` | IAM and bucket policies | The official ID number used for permissions |
| **ETag** | `"9b2cf535f27731c974343645a3985328"` | Checking whether the content changed | The fingerprint |

## 2. S3 URI: use it in commands

URI stands for Uniform Resource Identifier. This command downloads the object to the current folder:

```bash
aws s3 cp s3://awswithsandeep/section5/s3-overview.pdf .
```

## 3. Object URL: open it in a browser

URL stands for Uniform Resource Locator. If the object is private, the plain URL gives "Access Denied".

To share a private object, create a temporary link called a **presigned URL**. This one is valid for 1 hour (3,600 seconds):

```bash
aws s3 presign s3://awswithsandeep/section5/s3-overview.pdf --expires-in 3600
```

> Anyone who has a presigned URL can use it until it expires, so share it carefully.

## 4. ARN: use it in policies

ARN stands for Amazon Resource Name. This IAM policy allows reading every object under `section5/`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::awswithsandeep/section5/*"
    }
  ]
}
```

The three colons (`:::`) are there because S3 bucket and object ARNs leave the Region and account number empty.

| ARN | Points to |
|---|---|
| `arn:aws:s3:::awswithsandeep` | The bucket itself |
| `arn:aws:s3:::awswithsandeep/*` | All objects in the bucket |
| `arn:aws:s3:::awswithsandeep/section5/*` | All objects under `section5/` |

## 5. ETag: detect changes

ETag stands for entity tag.

- New content normally gives a new ETag.
- Renaming the file on your computer doesn't affect it.
- It is often the file's MD5 hash, but not for multipart uploads or some encrypted objects. Multipart ETags end with the number of parts, such as `-5`.

> Don't rely on the ETag as an MD5 checksum.

## 6. Production examples

| Example | What it uses |
|---|---|
| A Jenkins job uploads a build | URI |
| A customer downloads an invoice | Presigned URL |
| An app's IAM role can read only one folder | ARN |
| A browser or CDN skips downloading an unchanged image again | ETag |

## 7. Quick revision

- **URI** is for commands.
- **URL** is for browsers.
- **ARN** is for permissions.
- **ETag** is for detecting changes.
