# IAM Access Analyzer for S3

IAM Access Analyzer for S3 shows which of your buckets can be reached by people outside your AWS account.

Related notes: [s3-security.md](s3-security.md), [s3-server-access-logs.md](s3-server-access-logs.md), [s3-storage-lens.md](s3-storage-lens.md)

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. What does it check?](#2-what-does-it-check)
- [3. What to do with a finding](#3-what-to-do-with-a-finding)
- [4. Rules to remember](#4-rules-to-remember)
- [5. Turn it on and see findings](#5-turn-it-on-and-see-findings)
- [6. Which S3 tool answers which question?](#6-which-s3-tool-answers-which-question)
- [7. Production example](#7-production-example)
- [8. Common problems](#8-common-problems)
- [9. Quick revision](#9-quick-revision)
- [References](#references)

## 1. The idea in simple words

Think of a guard who checks every door of a house and says, "This one is open to strangers."

The guard checks whether a door **can** be opened, not whether anyone walked in.

## 2. What does it check?

It reads the rules that give access to your buckets:

- Bucket policies
- Bucket ACLs
- Access point policies, including Multi-Region Access Points

Each problem it reports is called a **finding**:

| Finding | Meaning | Risk |
|---|---|---|
| **Public access** | Anyone on the internet can reach the bucket | High, unless it is meant to be public |
| **Cross-account access** | Another AWS account can reach the bucket | Check that you know and trust the account |

## 3. What to do with a finding

| Situation | Action |
|---|---|
| The access is a mistake | **Block all public access**, or remove the rule that allows it |
| The access is needed, but the policy allows too much | **Change the policy** |
| The access is intended, such as a partner account | **Archive** the finding |

You can make an archived finding active again later. You can also download all findings for a Region as a CSV file.

> **Before you block access:** check that no website or app depends on that bucket, or you could cause an outage.

## 4. Rules to remember

- Create an analyzer in **each Region** where you have buckets. It must be an **account-level** analyzer.
- It shows who **can** get in, not who **did**. For that, use access logs or CloudTrail.
- Findings aren't instant:

| Change | Findings update within |
|---|---|
| Bucket policy or ACL | 30 minutes |
| Account-level Block Public Access | 6 hours |
| Multi-Region Access Point | 6 hours |

### Cost

| Feature | Price |
|---|---|
| **External access** findings (public and cross-account), used for S3 | Free |
| Unused access findings | $0.20 per IAM role or user per month |
| Internal access findings | $9.00 per resource per Region per month |
| Custom policy checks | $0.0020 per API call |

These prices are from the [AWS pricing page](https://aws.amazon.com/iam/access-analyzer/pricing/) in December 2026. For S3 public and shared access, you need only the free one.

## 5. Turn it on and see findings

In the console, create the analyzer in **IAM > Access Analyzer**. Then open **S3 > IAM Access Analyzer for S3** to see the findings.

With the CLI:

```bash
# 1. Is there already an analyzer in this Region?
aws accessanalyzer list-analyzers --region ap-south-1

# 2. If not, create one (repeat for each Region you use)
aws accessanalyzer create-analyzer --region ap-south-1 \
  --analyzer-name external-access --type ACCOUNT

# 3. List findings for S3 buckets
#    (use the ARN from step 1 or 2)
aws accessanalyzer list-findings-v2 --region ap-south-1 \
  --analyzer-arn arn:aws:access-analyzer:ap-south-1:111122223333:analyzer/external-access \
  --filter '{"resourceType": {"eq": ["AWS::S3::Bucket"]}}'
```

To block public access on one bucket:

```bash
aws s3api put-public-access-block --bucket awswithsandeep-test \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

## 6. Which S3 tool answers which question?

| Question | Tool |
|---|---|
| Who outside **can** access my bucket? | **Access Analyzer** |
| Who **did** access it? | [Access logs](s3-server-access-logs.md), CloudTrail |
| Which files do I have? | [Inventory](s3-inventory.md) |
| Where is my storage growing? | [Storage Lens](s3-storage-lens.md) |
| Do my files hold personal data? | [Macie](amazon-macie.md) |

## 7. Production example

Your company has 200 buckets:

1. Access Analyzer shows that `awswithsandeep-test` is public.
2. The team checks the access logs and asks the owner. No website or app needs it.
3. They turn on Block Public Access for the bucket.
4. Another finding shows a bucket shared with a payment partner's account. This is intended, so they archive it.

## 8. Common problems

| Problem | What to check |
|---|---|
| No findings page, or it asks for an analyzer | Create an account-level analyzer in that Region |
| A bucket is missing | Is it in a different Region? Change the Region |
| The finding is still there after a fix | Wait 30 minutes, or up to 6 hours for account-level changes |
| S3 says "public", but there is no finding | Look for unsupported actions in the bucket policy, and remove them |

## 9. Quick revision

- **Access Analyzer** answers: who outside **can** access my bucket?
- **Public** means anyone, and **cross-account** means another AWS account.
- **One analyzer per Region.**
- **External access findings** are free.
- **Archive** means the access is intended.

## References

- [IAM Access Analyzer for S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-analyzer.html)
- [What is IAM Access Analyzer?](https://docs.aws.amazon.com/IAM/latest/UserGuide/what-is-access-analyzer.html)
- [Pricing](https://aws.amazon.com/iam/access-analyzer/pricing/)
