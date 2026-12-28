# CloudWatch Logs Aggregation

**Log aggregation** means bringing logs from many accounts and Regions into one place, so you search once instead of signing in to each account.

Related notes: [cloudwatch-logs.md](cloudwatch-logs.md) (S3 export, subscription filters, Logs Insights), [cloudwatch-dashboards-and-sharing.md](cloudwatch-dashboards-and-sharing.md)

Checked against the AWS documentation in December 2026. There was no course slide for this topic.

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. Three ways to do it](#2-three-ways-to-do-it)
- [3. Centralization rules](#3-centralization-rules)
- [4. Search the central logs](#4-search-the-central-logs)
- [5. Production example](#5-production-example)
- [6. Common problems](#6-common-problems)
- [7. Quick revision](#7-quick-revision)
- [References](#references)

## 1. The idea in simple words

Think of a company with many branch offices. Each branch keeps its own records, and also sends a copy to head office. When something goes wrong, head office can check every branch in one room.

| In the company | In AWS |
|---|---|
| Branch office | **Source account** (dev, test, payment, orders) |
| Head office | **Destination account** (the central logging account) |
| "Send us a copy of every record" | **Centralization rule** |

## 2. Three ways to do it

| | **Centralization** | **Subscription filter** | **Cross-account observability** |
|---|---|---|---|
| What happens | AWS copies logs to a central account | Logs are sent to Kinesis, Firehose or Lambda | Logs stay where they are, and you view them from a monitoring account |
| Makes a copy? | Yes | Yes | No, for logs |
| Many Regions? | **Yes** | The log group and destination must be in the same Region | **No**, one Region at a time |
| Needs AWS Organizations? | Yes | No | No, but it makes setup easier |
| Extra charge | First copy free. A backup copy is paid | You pay for the services it uses | None for logs |
| Use it when | You want one safe, central copy | You need to process logs, or send them to S3 or another tool | You only want to look at logs from many accounts |

"First copy free" means there is no extra ingestion or transfer charge. You still pay to **store** the logs in the central account.

The setup for cross-account subscription filters is in [cloudwatch-logs.md](cloudwatch-logs.md#8-logs-from-many-accounts).

## 3. Centralization rules

```text
Account: payment (Mumbai)   ──┐
Account: orders  (Mumbai)   ──┼─> centralization rule ─> Central logging account (Mumbai)
Account: orders  (Virginia) ──┘                              └─> optional backup Region
```

### Before you start

- All accounts must be in the same **AWS Organization**.
- Turn on **trusted access** for CloudWatch. Do it in the console, because that also creates the role it needs.
- Use the **management account** or a **delegated administrator** account.

### Steps in the console

1. Open **CloudWatch**, then **Settings**, then the **Organization** tab.
2. Choose **Configure rule**.
3. **Source:** choose the accounts (some, an organizational unit, or all) and the Regions.
4. **Destination:** choose the central account, its main Region, and a backup Region if you need one.
5. **Data:** choose all log groups or only some, and what to do with KMS-encrypted logs.
6. Review and create.

### Rules to remember

| Rule | Detail |
|---|---|
| **Only new logs** | Logs from before the rule are not copied |
| **Same names are merged** | By default, `/shop/payment` from every account goes into one `/shop/payment` group. To keep them apart, add the account ID to the destination name |
| **You can see the source** | AWS adds `@aws.account` and `@aws.region` to each log |
| **Raw logs only** | Log transformations made in the source account are not copied |
| **KMS logs** | Choose to copy with a destination key, copy without your own key, or skip them |
| **Alarms and filters** | You can create metric filters and subscription filters on the central log groups |

## 4. Search the central logs

Find which account has the most errors, using Logs Insights in the central account:

```text
filter @message like /ERROR/
| stats count(*) as errors by @aws.account, @aws.region
| sort errors desc
```

## 5. Production example

A shopping company has 20 AWS accounts in 2 Regions.

1. The platform team creates one centralization rule for the whole organization.
2. All new logs are copied to a central logging account.
3. Source accounts keep logs for 7 days, and the central account keeps them for 1 year.
4. One night, orders fail. The engineer runs one query and sees that all the errors come from the payment account.
5. If someone deletes logs in the payment account, the central copy is still there for the security team.

## 6. Common problems

| Problem | What to check |
|---|---|
| Old logs are missing | Normal. Only logs that arrive after the rule are copied |
| Nothing is copied | Is trusted access on? Are the accounts in the same organization? |
| Encrypted log groups are missing | Check the KMS choice in the rule |
| Your own KMS key fails in the central account | The key needs the tag `LogsManaged = true` |
| Can't tell which account a log came from | Use `@aws.account`, or put the account ID in the log group name |
| Higher bill than expected | You store the logs twice. Set retention in both places |

## 7. Quick revision

- **Aggregation** is many accounts and Regions into one place.
- **Centralization** copies logs. It needs AWS Organizations and works across Regions.
- **Cross-account observability** only shows logs, and works in one Region at a time.
- **Subscription filter** sends logs for processing.
- Only **new** logs are centralized. The first copy is free, but storage is not.

## References

- [Log centralization](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/CloudWatchLogs_Centralization.html)
- [Compare the cross-account methods](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/CloudWatch-Cross-Account-Methods.html)
- [Cross-account observability](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/CloudWatch-Unified-Cross-Account.html)
- [AWS blog on centralization](https://aws.amazon.com/blogs/mt/simplifying-log-management-using-amazon-cloudwatch-logs-centralization/) (price and the source fields)
