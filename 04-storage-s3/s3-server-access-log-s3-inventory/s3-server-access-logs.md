# S3 Server Access Logs

S3 Server Access Logs record the requests made to your bucket: who made them, when, and what they did.

Related notes: [s3-inventory.md](s3-inventory.md), [s3-security.md](s3-security.md), [s3-lifecycle.md](s3-lifecycle.md)

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. What is in a log record?](#2-what-is-in-a-log-record)
- [3. Rules to remember](#3-rules-to-remember)
- [4. Turn on logging](#4-turn-on-logging)
- [5. Search the logs with Athena](#5-search-the-logs-with-athena)
- [6. Access logs or CloudTrail?](#6-access-logs-or-cloudtrail)
- [7. Production examples](#7-production-examples)
- [8. Common problems](#8-common-problems)
- [9. Quick revision](#9-quick-revision)
- [References](#references)

## 1. The idea in simple words

Think of the visitor register at an office gate. It records who came, when, and what they did.

Use access logs to find out:

- Who deleted or downloaded a file
- Why users get 403 errors
- Which files are used most

## 2. What is in a log record?

Each line in a log file is one request. These are the most useful fields:

| Field | Example | Meaning |
|---|---|---|
| Time | `[06/Feb/2019:00:00:38 +0000]` | When the request came, in UTC |
| Remote IP | `192.0.2.3` | Where it came from |
| Requester | An IAM user or role, or `-` | Who made it. `-` means not signed in |
| Operation | `REST.GET.OBJECT` | What they did |
| Key | `images/picture.jpg` | Which file |
| HTTP status | `200`, `403`, `404` | The result |
| Error code | `AccessDenied` | Why it failed |

## 3. Rules to remember

- Logging is **off by default**.
- The log bucket must be in the **same Region and the same AWS account** as the source bucket.
- Use a **separate bucket** for logs. Logging a bucket into itself creates logs about logs, which keep growing.
- Most logs arrive **within a few hours**.
- Delivery is **best effort**. A record can arrive late, arrive twice, or not arrive at all.
- There is **no charge for delivering logs to S3**. You pay for storing them, and for reading them.
- Add a **lifecycle rule** to delete old logs.

### Newer option: CloudWatch Logs

S3 can also send access logs to **CloudWatch Logs**, instead of or as well as a bucket.

| | S3 bucket | CloudWatch Logs |
|---|---|---|
| Format | Text separated by spaces | Structured (JSON) |
| Collect from other accounts and Regions | No | Yes |
| KMS encryption | No, SSE-S3 only | Yes |
| Cost | Storage only | You pay for the logs sent |

## 4. Turn on logging

This example logs `awswithsandeep` into `awswithsandeep-logs`.

**Step 1. Let S3 write to the log bucket.** Save this as `policy.json`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "S3ServerAccessLogsPolicy",
      "Effect": "Allow",
      "Principal": {
        "Service": "logging.s3.amazonaws.com"
      },
      "Action": "s3:PutObject",
      "Resource": "arn:aws:s3:::awswithsandeep-logs/access-logs/*",
      "Condition": {
        "ArnLike": {
          "aws:SourceArn": "arn:aws:s3:::awswithsandeep"
        },
        "StringEquals": {
          "aws:SourceAccount": "111122223333"
        }
      }
    }
  ]
}
```

**Step 2. Say where the logs go.** Save this as `logging.json`:

```json
{
  "LoggingEnabled": {
    "TargetBucket": "awswithsandeep-logs",
    "TargetPrefix": "access-logs/"
  }
}
```

**Step 3. Apply both:**

```bash
# The policy goes on the LOG bucket
# (this replaces any policy already on that bucket)
aws s3api put-bucket-policy --bucket awswithsandeep-logs --policy file://policy.json

# The logging setting goes on the SOURCE bucket
aws s3api put-bucket-logging --bucket awswithsandeep \
  --bucket-logging-status file://logging.json

# Check it
aws s3api get-bucket-logging --bucket awswithsandeep
```

For about the first hour, some requests may not be logged.

## 5. Search the logs with Athena

**Athena** lets you search files in S3 using SQL. First create the table with the statement in the [AWS guide](https://docs.aws.amazon.com/AmazonS3/latest/userguide/using-s3-access-logs-to-identify-requests.html). Then you can ask questions.

Who deleted a file?

```sql
SELECT requestdatetime, remoteip, requester, key
FROM s3_access_logs_db.mybucket_logs
WHERE key = 'images/picture.jpg' AND operation LIKE '%DELETE%';
```

Who is getting 403 errors?

```sql
SELECT requestdatetime, remoteip, requester, operation, key, errorcode
FROM s3_access_logs_db.mybucket_logs
WHERE httpstatus = '403';
```

Athena charges for the data it scans, so keep the date range small on big log buckets.

## 6. Access logs or CloudTrail?

| | Server Access Logs | CloudTrail data events |
|---|---|---|
| Speed | Within a few hours | About every 5 minutes |
| Proof that a log file wasn't changed | No | Yes, with log file validation |
| Lifecycle deletes and moves | Yes | No |
| Requests with a wrong login | Yes | No |
| `AccessDenied` requests | Yes | Yes |
| Format | Text separated by spaces | JSON |
| Cost | Storage only | A fee for data events, plus storage |

For strict auditing, use CloudTrail data events. For everyday troubleshooting, access logs cost less.

## 7. Production examples

| Example | How access logs help |
|---|---|
| A customer's file is missing | Search for `DELETE` on that file to see who removed it |
| An app suddenly gets 403 errors | Check the requester and error code, then fix the policy |
| The bill for requests goes up | Find which IP address or app sends the most requests |

## 8. Common problems

| Problem | What to check |
|---|---|
| No logs after a few hours | Does the log bucket's policy allow `logging.s3.amazonaws.com`? Is there a `Deny` that blocks it? |
| Logs can't be delivered | The log bucket must not have **Object Lock** or **Requester Pays** turned on |
| Logs arrive but can't be opened | The log bucket must use **SSE-S3**, not SSE-KMS |
| Log bucket keeps growing | Add a lifecycle rule, and make sure the bucket isn't logging into itself |

## 9. Quick revision

- **Access logs** answer: who did what, and when?
- **Off by default**, and delivered within a few hours.
- **Log bucket:** separate, same Region, same account, SSE-S3.
- **Best effort** means a few records can be missing.
- **CloudTrail** is for strict auditing.

## References

- [Server access logging](https://docs.aws.amazon.com/AmazonS3/latest/userguide/ServerLogs.html)
- [Turning on server access logging](https://docs.aws.amazon.com/AmazonS3/latest/userguide/enable-server-access-logging.html)
- [Log format](https://docs.aws.amazon.com/AmazonS3/latest/userguide/LogFormat.html)
- [Access logs compared with CloudTrail](https://docs.aws.amazon.com/AmazonS3/latest/userguide/logging-with-S3.html)
- [Troubleshooting](https://docs.aws.amazon.com/AmazonS3/latest/userguide/troubleshooting-server-access-logging.html)
