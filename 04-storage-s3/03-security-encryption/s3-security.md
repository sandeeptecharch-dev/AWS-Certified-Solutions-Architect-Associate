# S3 Security

S3 security has two layers. The **access layer** decides who can reach the data, and the **data layer** protects the data itself.

Related notes: [s3-bucket-and-objects.md](s3-bucket-and-objects.md), [s3-uri-url-arn-etag.md](s3-uri-url-arn-etag.md), [s3-storage-classes.md](s3-storage-classes.md)

## Contents

- [1. The two layers](#1-the-two-layers)
- [2. Access layer](#2-access-layer)
- [3. Reading a bucket policy](#3-reading-a-bucket-policy)
- [4. Cross-account access](#4-cross-account-access)
- [5. Network restrictions](#5-network-restrictions)
- [6. Data layer](#6-data-layer)
- [7. Production example: customer invoices](#7-production-example-customer-invoices)
- [8. Common problems](#8-common-problems)
- [9. Quick revision](#9-quick-revision)

## 1. The two layers

Think of a bank locker.

| Layer | Question | Bank example | S3 features |
|---|---|---|---|
| **Access** | Who can enter, and from where? | Guard and visitor list | Block Public Access, bucket policy, IAM policy, ACL |
| **Data** | Is the item safe from reading, changing or deleting? | Locked box and time lock | Encryption, versioning, Object Lock, MFA Delete |

```text
S3 Security
├── Access layer
│   ├── Block Public Access
│   ├── IAM policy
│   ├── ACL (old method)
│   └── Bucket policy
│       ├── Restrict access to a user or role
│       ├── Cross-account access
│       └── Restrict access by VPC or IP address
└── Data layer
    ├── Encryption
    ├── Versioning
    ├── MFA Delete
    └── Object Lock
```

## 2. Access layer

| Feature | What it does |
|---|---|
| **Block Public Access** | The main safety switch. It overrides policies that would make data public, and is on by default for new buckets |
| **IAM policy** | Attached to a user or role. "What can this person do?" |
| **Bucket policy** | Attached to the bucket. "Who can use this bucket?" |
| **ACL** (Access Control List) | The old method, off by default for new buckets. Avoid it unless something needs it |

### How AWS decides

1. An explicit **Deny** always wins.
2. Otherwise there must be an **Allow**.
3. If there is neither, access is denied.

## 3. Reading a bucket policy

A bucket policy is written in JSON. This one lets the user JohnDoe upload files, but only when the upload is tagged `Department=Finance`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowFinanceUploads",
      "Effect": "Allow",
      "Principal": {
        "AWS": "arn:aws:iam::111122223333:user/JohnDoe"
      },
      "Action": [
        "s3:PutObject",
        "s3:PutObjectTagging"
      ],
      "Resource": "arn:aws:s3:::awswithsandeep/*",
      "Condition": {
        "StringEquals": {
          "s3:RequestObjectTag/Department": "Finance"
        }
      }
    }
  ]
}
```

| Part | Meaning | In this policy |
|---|---|---|
| Principal | Who | JohnDoe |
| Effect | Allow or Deny | Allow |
| Action | Do what | Upload a file and set its tags |
| Resource | On what | Every object in the bucket |
| Condition | Only when | The upload is tagged `Department=Finance` |

### Bucket or objects?

| Resource | Means | Used for |
|---|---|---|
| `arn:aws:s3:::awswithsandeep` | The bucket | Listing files (`s3:ListBucket`) |
| `arn:aws:s3:::awswithsandeep/*` | The objects | Reading and uploading (`s3:GetObject`, `s3:PutObject`) |

Other common uses of a bucket policy are public read for a website, requiring encryption at upload, and cross-account access.

## 4. Cross-account access

User A in Account A needs a file from a bucket in Account B. **Both sides must agree.** It is like visiting an office: they put you on the guest list, and your manager approves the trip.

```text
Account A (111111111111)              Account B (222222222222)
User A                                S3 bucket
IAM policy: allows User A  ------->   Bucket policy: allows Account A
```

**Step 1. Bucket policy in Account B:**

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowAccountA",
      "Effect": "Allow",
      "Principal": {
        "AWS": "arn:aws:iam::111111111111:root"
      },
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::awswithsandeep/*"
    }
  ]
}
```

Here `:root` means the whole account, not only its root user. Account IDs always have 12 digits.

**Step 2. IAM policy for User A in Account A:**

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::awswithsandeep/*"
    }
  ]
}
```

An IAM policy has no `Principal`, because it is already attached to the user. If the objects use SSE-KMS encryption, User A also needs permission to use the KMS key.

## 5. Network restrictions

| Allow only from | Condition key | Needs a VPC endpoint? |
|---|---|---|
| One VPC | `aws:SourceVpc` | Yes |
| One VPC endpoint | `aws:SourceVpce` | Yes |
| Private IPs in a VPC | `aws:VpcSourceIp` | Yes |
| Public IPs, such as your office | `aws:SourceIp` | No |

These policies say "**Deny** if the request is **not** from here". They block everyone else but give nobody access, so you still need an Allow in an IAM or bucket policy.

> **Warning: don't lock yourself out.** `Deny` on `s3:*` for everyone also blocks you in the AWS console if you aren't on the allowed network. Try it on a test bucket first. If you are locked out, the root user of the bucket's account can delete the bucket policy.

Replace the sample bucket name, IDs and IP addresses with your own.

### Only from one VPC (uploads)

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "PutObjectIfNotVPCID",
      "Effect": "Deny",
      "Principal": "*",
      "Action": "s3:PutObject",
      "Resource": "arn:aws:s3:::awswithsandeep/*",
      "Condition": {
        "StringNotEqualsIfExists": {
          "aws:SourceVpc": "vpc-1234567890abcdef0"
        },
        "Bool": {
          "aws:ViaAWSService": "false"
        }
      }
    }
  ]
}
```

The `aws:ViaAWSService` part avoids blocking AWS services that make the request for you.

### Only from specific VPC endpoints

```json
{
  "Version": "2012-10-17",
  "Id": "VPCe",
  "Statement": [
    {
      "Sid": "VPCe",
      "Effect": "Deny",
      "Principal": "*",
      "Action": "s3:*",
      "Resource": [
        "arn:aws:s3:::awswithsandeep",
        "arn:aws:s3:::awswithsandeep/*"
      ],
      "Condition": {
        "StringNotEquals": {
          "aws:SourceVpce": [
            "vpce-1111111",
            "vpce-2222222"
          ]
        }
      }
    }
  ]
}
```

### Only from private IPs in a VPC

Use the endpoint policy above, but replace its `Condition` with this:

```json
{
  "Condition": {
    "NotIpAddress": {
      "aws:VpcSourceIp": [
        "10.1.1.1/32",
        "172.1.1.1/32"
      ]
    }
  }
}
```

### Only from public IPs, such as your office

Use the endpoint policy above, but replace its `Condition` with this:

```json
{
  "Condition": {
    "NotIpAddress": {
      "aws:SourceIp": [
        "11.11.11.11/32",
        "22.22.22.22/32"
      ]
    }
  }
}
```

`/32` means exactly one IP address.

## 6. Data layer

| Feature | Protects against | Note |
|---|---|---|
| **Encryption** | Someone reading the raw data | New objects are encrypted automatically (SSE-S3). Use SSE-KMS to control and audit the key |
| **Versioning** | Accidental overwrite or delete | A normal delete only hides the file, so you can recover it |
| **MFA Delete** | Permanently deleting versions | Needs an MFA code. Only the root user can turn it on |
| **Object Lock** | Anyone deleting or changing a version for a set time | Needs versioning |

Object Lock has two modes:

| Mode | Who can remove the lock early |
|---|---|
| Governance | Only users with a special permission |
| Compliance | Nobody, not even the root user |

## 7. Production example: customer invoices

- Block Public Access is on, and ACLs are off.
- Only the app's IAM role can read and upload.
- The app's own traffic goes through a VPC endpoint.
- Encryption uses SSE-KMS, and versioning is on.
- Object Lock keeps invoices for the legally required period.
- Customers download through short-lived presigned URLs.

> Don't add a "deny if not from my VPC" policy to this bucket. Customers use presigned URLs from the internet, so that policy would block them too.

## 8. Common problems

| Problem | What to check |
|---|---|
| `403 Access Denied` | Look for a Deny first, then for a missing Allow in the IAM or bucket policy |
| Can read a file but can't list the bucket | `s3:ListBucket` needs the bucket ARN, without `/*` |
| Bucket policy is rejected | `Principal` must be present, and must not be a JSON object inside quotes |
| Public policy doesn't work | Block Public Access is overriding it |
| Cross-account access fails | Both the bucket policy and the user's IAM policy must allow it |

## 9. Quick revision

- **Access layer** is who can enter, and **data layer** is keeping the data safe.
- **Deny** always wins, and without an **Allow** there is no access.
- **IAM policy** is attached to a person or role, and **bucket policy** is attached to the bucket.
- **Cross-account** needs permission on both sides.
- **Versioning** recovers files, and **Object Lock** stops them being deleted.
- In short: block public access, allow only who needs it, encrypt, and keep versions.
