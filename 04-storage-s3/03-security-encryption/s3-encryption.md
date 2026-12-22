# S3 Encryption

Encryption turns readable data into scrambled data that only the right key can open. In S3, you protect data while it travels (**in transit**) and while it is stored (**at rest**).

Related notes: [s3-security.md](s3-security.md), [s3-bucket-and-objects.md](s3-bucket-and-objects.md)

## Contents

- [1. In transit and at rest](#1-in-transit-and-at-rest)
- [2. Server-side and client-side encryption](#2-server-side-and-client-side-encryption)
- [3. The options: who holds the key?](#3-the-options-who-holds-the-key)
- [4. Request headers and commands](#4-request-headers-and-commands)
- [5. Force HTTPS with a bucket policy](#5-force-https-with-a-bucket-policy)
- [6. Good to know](#6-good-to-know)
- [7. Production example: a hospital app](#7-production-example-a-hospital-app)
- [8. How to choose](#8-how-to-choose)
- [9. Quick revision](#9-quick-revision)

## 1. In transit and at rest

Think of sending jewellery.

| | Meaning | Example | How S3 does it |
|---|---|---|---|
| **In transit** | Data moving between you and S3 | Armoured van | HTTPS (TLS) |
| **At rest** | Data stored on AWS disks | Locked safe | Server-side or client-side encryption |

You need both. A safe doesn't help if the jewellery is stolen on the road.

```text
Your computer  ---- HTTPS: data in transit ---->  S3 bucket: data at rest (encrypted)
```

## 2. Server-side and client-side encryption

| | Server-side encryption (SSE) | Client-side encryption |
|---|---|---|
| Who encrypts | S3, before saving the file | You, before sending the file |
| Who decrypts | S3, when a permitted user downloads it | You, after downloading it |
| What S3 receives | The readable file, over HTTPS | Only scrambled data |
| Tool | Built into S3 | Amazon S3 Encryption Client |

```text
Server-side:  file ---- HTTPS ----> S3 encrypts it ----> saved encrypted
Client-side:  file -> you encrypt it ---- HTTPS ----> saved as received
```

## 3. The options: who holds the key?

| Type | Who manages the key | Locker example | Use it for |
|---|---|---|---|
| **SSE-S3** | S3 | The bank keeps the key | Most data. Free and on by default |
| **SSE-KMS** | AWS KMS; you can control the key's permissions | The bank keeps it, and every use is logged | Sensitive data and audits |
| **SSE-C** | You; you send the key with every request | You bring the key each time | Rare special cases |
| **Client-side** | You or KMS | You lock the box at home | Data that S3 must never see unencrypted |

**KMS** means Key Management Service. The **C** in SSE-C means customer-provided keys.

## 4. Request headers and commands

| Type | Request header |
|---|---|
| SSE-S3 | `x-amz-server-side-encryption: AES256` (optional, because it is the default) |
| SSE-KMS | `x-amz-server-side-encryption: aws:kms` |
| SSE-C | `x-amz-server-side-encryption-customer-algorithm: AES256` and `x-amz-server-side-encryption-customer-key: <Base64 of your 256-bit key>`, plus an MD5 of the key |

The AWS CLI and SDKs add these headers for you:

```bash
# SSE-S3: nothing extra needed, it is the default
aws s3 cp file.pdf s3://awswithsandeep/

# SSE-KMS with your own key
aws s3 cp file.pdf s3://awswithsandeep/ --sse aws:kms --sse-kms-key-id alias/my-key

# Check how an object is encrypted
aws s3api head-object --bucket awswithsandeep --key file.pdf
```

SSE-C works only over HTTPS, because the key itself is sent in the request.

## 5. Force HTTPS with a bucket policy

This policy means: **deny everything if the request is not secure**.

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "RestrictToTLSRequestsOnly",
      "Effect": "Deny",
      "Principal": "*",
      "Action": "s3:*",
      "Resource": [
        "arn:aws:s3:::awswithsandeep",
        "arn:aws:s3:::awswithsandeep/*"
      ],
      "Condition": {
        "Bool": {
          "aws:SecureTransport": "false"
        }
      }
    }
  ]
}
```

| Request | `aws:SecureTransport` | Result |
|---|---|---|
| HTTP | `false` | Blocked |
| HTTPS | `true` | Not blocked, but it still needs an Allow from another policy |

## 6. Good to know

- **SSE-KMS gives two locks.** A user needs S3 permission **and** permission to use the KMS key. Without the second one, they get "Access Denied".

  | Action | KMS permission needed |
  |---|---|
  | Download | `kms:Decrypt` |
  | Upload | `kms:GenerateDataKey` |
  | Multipart upload of a large file | Both |

- **KMS requests cost money.** Turning on **S3 Bucket Keys** reduces them. It also means fewer entries in CloudTrail, so you no longer see one for every object.
- **With SSE-C, if you lose the key, you lose the data.** AWS doesn't store it.
- **SSE-C may be blocked.** AWS has moved to blocking it by default on new buckets, so you may need to enable it first.
- **Changing the bucket's default encryption affects only new uploads.** Old objects stay as they were until you copy them again.

## 7. Production example: a hospital app

| Data | Encryption |
|---|---|
| Website images | SSE-S3 |
| Patient reports | SSE-KMS with the hospital's own key. CloudTrail records its use |
| Extremely sensitive files | Client-side: encrypted in the app before upload |
| Every bucket | The HTTPS-only policy |

## 8. How to choose

| Need | Choose |
|---|---|
| Normal data | SSE-S3 |
| Control or an audit trail of the key | SSE-KMS |
| S3 must never see the readable data | Client-side |

## 9. Quick revision

- **In transit** is the journey, protected by HTTPS.
- **At rest** is the storage, protected by encryption.
- **SSE-S3** means S3 holds the key, **SSE-KMS** means KMS holds it, and **SSE-C** means you hold it.
- **Client-side** means you encrypt the file before sending it.
- **`aws:SecureTransport`** is the condition key that forces HTTPS.
