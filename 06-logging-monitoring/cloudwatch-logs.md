# Amazon CloudWatch Logs

**CloudWatch Logs** collects logs from your servers, applications and AWS services in one place. You can store them, search them, raise alarms on them, and send them to other services.

Related notes: [amazon-cloudwatch.md](amazon-cloudwatch.md) (metrics, alarms, metric filters), [s3-versioning-and-object-lock.md](s3-versioning-and-object-lock.md), [s3-lifecycle.md](s3-lifecycle.md)

Checked against the AWS documentation in December 2026.

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. Where logs come from](#2-where-logs-come-from)
- [3. Retention, log class and encryption](#3-retention-log-class-and-encryption)
- [4. Send EC2 logs to CloudWatch](#4-send-ec2-logs-to-cloudwatch)
- [5. Send logs to other services](#5-send-logs-to-other-services)
- [6. S3 export](#6-s3-export)
- [7. Subscription filters](#7-subscription-filters)
- [8. Logs from many accounts](#8-logs-from-many-accounts)
- [9. Search with Logs Insights](#9-search-with-logs-insights)
- [10. Other Insights features and dashboard sharing](#10-other-insights-features-and-dashboard-sharing)
- [11. Production examples](#11-production-examples)
- [12. Common problems](#12-common-problems)
- [13. Corrections to the course slides](#13-corrections-to-the-course-slides)
- [14. Quick revision](#14-quick-revision)
- [References](#references)

## 1. The idea in simple words

Think of a library.

| In a library | In CloudWatch Logs | Example |
|---|---|---|
| A shelf for one subject | **Log group:** logs of one application | `/shop/payment` |
| One book on the shelf | **Log stream:** logs from one source | `i-1234567890abcdef0` |
| One line in the book | **Log event:** a time and a message | `ERROR Credit exceeded` |

Settings such as retention are made on the **log group**, and apply to all its streams.

## 2. Where logs come from

| Source | How its logs reach CloudWatch |
|---|---|
| **Lambda** | Automatically, if the function's role allows it |
| **ECS** | Set the `awslogs` log driver in the task definition |
| **Elastic Beanstalk, API Gateway, CloudTrail, Route 53, VPC Flow Logs** | Turn it on in that service |
| **EC2 and your own servers** | Install the **CloudWatch agent** |
| **Your own application** | The agent reads its log file, or the app calls the AWS API |

## 3. Retention, log class and encryption

### Retention

Logs are kept **forever by default**, and you pay for that storage. You can choose from 1 day to 10 years, using fixed values such as 7, 30, 90 or 365 days.

```bash
aws logs put-retention-policy --log-group-name /shop/payment --retention-in-days 30
```

### Log class

The slide says "Infrequent Access (Logs-IA)". AWS now calls it **Essentials (formerly Infrequent Access)**. It costs less but does less. The agent setting still uses the value `INFREQUENT_ACCESS`.

| Feature | Standard | Essentials (Infrequent Access) |
|---|---|---|
| Logs Insights queries | Yes | Yes, most commands |
| Export to S3 | Yes | Yes |
| KMS encryption, masking sensitive data | Yes | Yes |
| **Subscription filters** | Yes | **No** |
| **Metric filters** (alarms from log lines) | Yes | **No** |
| **Live Tail** (watch logs as they arrive) | Yes | **No** |
| Anomaly detection, field indexes | Yes | **No** |
| Container Insights and Lambda Insights logs | Yes | **No** |

> **You can't change the class after the log group is created.** Use Standard for applications that need alerts. Use Essentials for logs you only search now and then.

### Encryption

Logs are always encrypted. If your company needs to control the key, for example for an audit, connect your own KMS key to the log group.

## 4. Send EC2 logs to CloudWatch

EC2 does **not** send its log files by default. You need two things:

1. An **IAM role** on the instance, which gives permission.
2. The **CloudWatch agent**, which reads the files and sends them.

```text
/var/log/shop/payment.log --> CloudWatch agent --> (IAM role) --> log group /shop/payment
```

### Step 1: IAM role

Attach the AWS managed policy `CloudWatchAgentServerPolicy` to the instance role. It is the easy choice for practice.

The policy on the slide uses `"Resource": "*"`, which allows writing to every log group. In production, limit it to your own log groups:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "logs:CreateLogGroup",
        "logs:CreateLogStream",
        "logs:PutLogEvents",
        "logs:DescribeLogStreams",
        "logs:PutRetentionPolicy"
      ],
      "Resource": "arn:aws:logs:ap-south-1:111122223333:log-group:/shop/*"
    }
  ]
}
```

`logs:PutRetentionPolicy` is needed because the config below sets the retention. This policy covers logs only, so add `cloudwatch:PutMetricData` if the agent also sends metrics.

### Step 2: Install the agent (Amazon Linux)

```bash
sudo yum install -y amazon-cloudwatch-agent
```

### Step 3: Create the config file

Save this as `/opt/aws/amazon-cloudwatch-agent/bin/config.json`:

```json
{
  "logs": {
    "logs_collected": {
      "files": {
        "collect_list": [
          {
            "file_path": "/var/log/shop/payment.log",
            "log_group_name": "/shop/payment",
            "log_stream_name": "{instance_id}",
            "retention_in_days": 30
          }
        ]
      }
    }
  }
}
```

`{instance_id}` is filled in by the agent, so each server gets its own log stream.

### Step 4: Start the agent

```bash
sudo /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config -m ec2 -s \
  -c file:/opt/aws/amazon-cloudwatch-agent/bin/config.json

# Check that it is running
sudo /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -m ec2 -a status
```

Run the `fetch-config` command again every time you change the config file.

### Step 5: Write a test log and check it

```bash
sudo mkdir -p /var/log/shop
echo '{"level":"ERROR","service":"payment","message":"Credit exceeded"}' \
  | sudo tee -a /var/log/shop/payment.log

aws logs tail /shop/payment --since 10m
```

Run `aws logs tail` from your own computer, because the role above can only write logs, not read them.

### Step 6: Clean up after practice

Terminate the EC2 instance and delete the log group. This deletes its logs permanently:

```bash
aws logs delete-log-group --log-group-name /shop/payment
```

### Your own (on-premises) servers

They can't use an EC2 role. Give the agent credentials in a profile named `AmazonCloudWatchAgent`, and use `-m onPremise` instead of `-m ec2`.

## 5. Send logs to other services

| | **S3 export** | **Subscription filter** |
|---|---|---|
| Speed | Logs can take up to 12 hours to be ready for export | Near real time, usually under 3 minutes |
| How it runs | A one-time task for a time range | Runs all the time |
| Which logs | All logs in the time range | Only logs that match the filter |
| Sends to | S3 | Kinesis Data Streams, Data Firehose, Lambda, OpenSearch, or an OTLP endpoint |
| Log class | Standard and Essentials | Standard only |
| Good for | A one-time copy, such as for an audit | Alerts, live analysis, continuous archiving |

**OTLP** (OpenTelemetry Protocol) is a common format for monitoring data. With it, logs can go straight to a monitoring tool outside AWS that accepts it. This is newer than the slides.

**S3 Tables integration** is another newer choice. It lets Athena and Redshift query your CloudWatch logs without an export.

## 6. S3 export

```bash
# Times are in milliseconds. This exports 1 December 2026 (UTC).
aws logs create-export-task \
  --task-name payment-2026-12-01 \
  --log-group-name /shop/payment \
  --from 1796083200000 --to 1796169600000 \
  --destination awswithsandeep-logs \
  --destination-prefix payment
```

| Rule | Detail |
|---|---|
| **Bucket Region** | Must be the same as the log group |
| **Bucket account** | Same account or another account |
| **Bucket policy** | Must allow `logs.<region>.amazonaws.com` to use `s3:GetBucketAcl` and `s3:PutObject` |
| **Encryption** | SSE-S3 (AES-256) or SSE-KMS. **DSSE-KMS is not supported** |
| **SSE-KMS key** | The key policy must also allow the CloudWatch Logs service |
| **Object Lock** | Supported, with a retention period |
| **Tasks at one time** | Only **1** per account, and this can't be increased |
| **Time limit** | A task stops after 24 hours. Use a shorter time range if this happens |

> **Don't use export as your daily archive.** AWS recommends subscriptions for that. Use a subscription filter to Data Firehose, which writes to S3 continuously.

## 7. Subscription filters

A subscription filter answers two questions: **which** logs, and **where** to send them.

```text
{"level":"INFO", ...}  ──┐
                         ├─> filter { $.level = "ERROR" } ──> only the ERROR log ──> Lambda
{"level":"ERROR", ...} ──┘
```

### Filter patterns

| Pattern | Matches |
|---|---|
| `""` (empty) | Every log |
| `ERROR` | Logs that contain `ERROR`. Capital letters matter |
| `{ $.level = "ERROR" }` | JSON logs where `level` is `ERROR` |
| `{ $.level = "ERROR" && $.service = "payment" }` | Both must be true |

A `{ $.level ... }` pattern works only if the application writes its logs as **JSON**.

### Example: send errors to Lambda

```bash
# 1. Allow CloudWatch Logs to run the function
aws lambda add-permission \
  --function-name payment-alert \
  --statement-id cloudwatch-logs \
  --principal logs.amazonaws.com \
  --action lambda:InvokeFunction \
  --source-arn "arn:aws:logs:ap-south-1:111122223333:log-group:/shop/payment:*" \
  --source-account 111122223333

# 2. Create the filter
aws logs put-subscription-filter \
  --log-group-name /shop/payment \
  --filter-name payment-errors \
  --filter-pattern '{ $.level = "ERROR" }' \
  --destination-arn arn:aws:lambda:ap-south-1:111122223333:function:payment-alert
```

The logs arrive compressed (gzip) and base64 encoded, so the function must unpack them:

```python
import base64, gzip, json

def lambda_handler(event, context):
    data = json.loads(gzip.decompress(base64.b64decode(event["awslogs"]["data"])))
    if data["messageType"] == "CONTROL_MESSAGE":   # AWS is only testing the connection
        return
    for log in data["logEvents"]:
        print(log["message"])                      # send your alert here
```

### Limits and behaviour

- **Up to 5 filters per log group.** The slide says 2, which is the old limit.
- You can also have **1 account-level filter** per Region, which covers many log groups.
- The same log can sometimes arrive **twice**, so your code should handle duplicates.
- If the destination is busy, CloudWatch retries for up to 24 hours. If permission is missing, logs can be **skipped**.

> **Avoid a loop.** Don't put a subscription filter on the log group of the Lambda function that receives the logs. Its own logs would trigger it again and again, and the bill would grow quickly.

## 8. Logs from many accounts

### Cross-account subscription

**Account A** has the logs. **Account B** receives them.

```text
Account A                              Account B
log group --> subscription filter ---> Destination --(IAM role)--> Kinesis, Firehose or Lambda
                                       (access policy allows account A)
```

| Step | Account | What to create |
|---|---|---|
| 1 | B | The Kinesis stream, Firehose stream or Lambda function |
| 2 | B | An **IAM role** that CloudWatch Logs uses to send to it |
| 3 | B | A CloudWatch Logs **destination** (`put-destination`) |
| 4 | B | An **access policy** on the destination that allows account A (`put-destination-policy`) |
| 5 | A | The subscription filter, using the destination's ARN |

For Lambda, account B must also allow CloudWatch Logs to invoke the function (`aws lambda add-permission`).

- The steps are the same for all three services.
- **Lambda works across accounts too.** The slide says it doesn't.
- The log group and the destination must be in the same Region.

### Log aggregation (centralization)

**Aggregation** means bringing logs from many accounts and Regions into one place. The simpler way today is **CloudWatch Logs centralization**. You write one rule, and AWS copies the logs into a central account.

- All accounts must be in the same **AWS Organization**.
- It copies only **new** logs, not old ones.
- You can put metric filters and subscription filters on the central log groups.

## 9. Search with Logs Insights

Show the 20 latest errors:

```text
fields @timestamp, @message
| filter @message like /ERROR/
| sort @timestamp desc
| limit 20
```

If the logs are JSON, you can use the field names directly. Count errors for each service:

```text
filter level = "ERROR"
| stats count(*) as errors by service
| sort errors desc
```

You pay for the amount of data scanned, so choose a short time range.

## 10. Other Insights features and dashboard sharing

These have "Insights" in the name, but they are **separate features**, not parts of Logs Insights.

| Feature | What it answers |
|---|---|
| **Container Insights** | How are my ECS, EKS and Kubernetes containers doing? |
| **Lambda Insights** | How much memory and CPU does my function use? Is it slow to start? |
| **Database Insights** | Which SQL queries are slowing down my database? |
| **Contributor Insights** | Who are the top users, IP addresses or URLs in my logs? (JSON or Common Log Format) |
| **Application Insights** | What is wrong with my application? It sets up monitoring and dashboards for you |

### Sharing a dashboard

| Way | Who can see it |
|---|---|
| **Email** | Up to 5 email addresses, each with its own password |
| **Public link** | Anyone who has the link |
| **SSO** | People who sign in through your company's login |

> **Be careful with public links.** People with access to a shared dashboard can also query **all** CloudWatch metrics and see the names and tags of **all** EC2 instances in the account.

## 11. Production examples

| Need | Solution |
|---|---|
| **Payment errors must reach the team quickly** | Subscription filter `{ $.level = "ERROR" }` to Lambda, which sends an alert |
| **Keep logs for 7 years at low cost** | Keep 30 days in CloudWatch. Send all logs through Firehose to S3, and move them to Glacier with a lifecycle rule |
| **An auditor asks for last month's logs** | One S3 export task to a bucket with Object Lock |
| **A company has 20 AWS accounts** | A centralization rule copies all logs to one central account |
| **An Auto Scaling server was terminated** | Its logs are still in CloudWatch, because the agent already sent them |
| **Find which IP address is flooding the site** | Contributor Insights on the access logs |

### Full example: payment application

```text
EC2 (payment app)
   │ CloudWatch agent
   ▼
Log group /shop/payment (Standard, 30 days)
   ├─> filter ERROR ──> Lambda ──> alert to the team
   ├─> filter all ────> Firehose ──> S3 ──> Glacier (long-term archive)
   └─> Logs Insights ──> engineer finds the cause
```

## 12. Common problems

| Problem | What to check |
|---|---|
| No log group appears | Is the agent running? Does the instance have the IAM role? Is the console in the right Region? |
| Config change has no effect | Run `fetch-config` again |
| Need the agent's own errors | Read `/opt/aws/amazon-cloudwatch-agent/logs/amazon-cloudwatch-agent.log` |
| Server in a private subnet sends nothing | It needs a NAT gateway or a VPC endpoint for CloudWatch Logs |
| Can't create a subscription filter | The log group may be Essentials class, or already have 5 filters |
| Filter matches nothing | Check that the logs are really JSON, and check capital letters |
| Export fails | Check the bucket policy, the bucket's Region, the KMS key policy, and that no other export is running |
| Exported file has missing recent logs | New logs can take up to 12 hours to be ready for export |
| High bill | Set retention, stop `DEBUG` logs, and check for a subscription loop |

## 13. Corrections to the course slides

| On the slide | Correct |
|---|---|
| Lambda target is not supported for cross-account | **It is supported**, through a CloudWatch Logs destination |
| Max 2 subscriptions per group | **5** per log group |
| Encryption using SSE-KMS and SSE-CMK | The choices are **SSE-S3 and SSE-KMS**. "CMK" only means a KMS key that you manage, so it is part of SSE-KMS |
| Firehose uses a resource policy, Kinesis uses an IAM role | Both use the **same** setup: an IAM role plus an access policy on the CloudWatch Logs destination |
| S3 export for long-term archival | Fine for one-time copies. For a continuous archive, AWS recommends **subscriptions** |
| Infrequent Access (Logs-IA) | Now called **Essentials** |
| Streams in "real-time" | **Near** real time, usually under 3 minutes |
| "Additional Logs Insights": Container, Lambda and others | Separate CloudWatch features, not parts of Logs Insights |
| IAM policy with `"Resource": "*"` | Works, but limit it to your log groups in production |

The **12-hour** delay for S3 export on the slide is correct.

Some AWS pages, such as the `PutSubscriptionFilter` API page, still show the old limit of 2 filters and don't list Lambda for cross-account. The quotas page and the user guide show the current rules. **For a course exam, remember that questions may still use the old answers.**

## 14. Quick revision

- **Log group** is one application. **Log stream** is one source. **Log event** is one line.
- **Retention** is forever by default. Set it to control cost.
- **Essentials** (Infrequent Access) has no subscription filters, metric filters or Live Tail, and the class can't be changed.
- **EC2 logs** need the CloudWatch agent **and** an IAM role.
- **S3 export:** up to 12 hours, one task at a time, same Region.
- **Subscription filter:** near real time, up to 5 per log group.
- **Cross-account:** Kinesis, Firehose and Lambda, through a destination.
- **Many accounts:** use centralization with AWS Organizations.
- **Logs Insights** searches logs. The other "Insights" are separate features.

## References

- [Log concepts](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/CloudWatchLogsConcepts.html)
- [Log classes](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/CloudWatch_Logs_Log_Classes.html)
- [CloudWatch Logs quotas](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/cloudwatch_limits_cwl.html)
- [Agent installation](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/manual-installation.html), [config file](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/CloudWatch-Agent-Configuration-File-Details.html) and [troubleshooting](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/troubleshooting-CloudWatch-Agent.html)
- [Agent on on-premises servers](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/install-CloudWatch-Agent-on-premise.html)
- [CloudWatchAgentServerPolicy](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/CloudWatchAgentServerPolicy.html)
- [S3 export](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/S3Export.html), [console steps and bucket policy](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/S3ExportTasksConsole.html) and [CreateExportTask](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_CreateExportTask.html)
- [Subscriptions](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/Subscriptions.html), [subscription filter examples](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/SubscriptionFilters.html) and [avoiding loops](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/Subscriptions-recursion-prevention.html)
- [Filter pattern syntax](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/FilterAndPatternSyntax.html)
- [Cross-account subscriptions](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/CrossAccountSubscriptions.html), including [Lambda](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/CrossAccountSubscriptions-Lambda.html) and [Firehose](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/CreateFirehoseStreamDestination-Account.html)
- [Log centralization](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/CloudWatchLogs_Centralization.html)
- [Contributor Insights](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/ContributorInsights-CreateRule.html), [Application Insights](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/cloudwatch-application-insights.html) and [what CloudWatch offers](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/WhatIsCloudWatch.html)
- [Dashboard sharing](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/cloudwatch-dashboard-sharing.html)
