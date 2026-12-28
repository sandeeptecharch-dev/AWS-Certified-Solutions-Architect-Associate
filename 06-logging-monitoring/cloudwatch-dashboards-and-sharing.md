# CloudWatch Dashboards and Sharing

A **CloudWatch dashboard** shows metrics, alarms and logs together on one page. You can share it with people who don't have an AWS account.

Related notes: [amazon-cloudwatch.md](amazon-cloudwatch.md) (metrics and alarms), [cloudwatch-insights.md](cloudwatch-insights.md)

Checked against the AWS documentation in December 2026.

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. Automatic and custom dashboards](#2-automatic-and-custom-dashboards)
- [3. Create a dashboard](#3-create-a-dashboard)
- [4. Many accounts and Regions](#4-many-accounts-and-regions)
- [5. Share a dashboard](#5-share-a-dashboard)
- [6. What a viewer can really see](#6-what-a-viewer-can-really-see)
- [7. Production examples](#7-production-examples)
- [8. Common problems](#8-common-problems)
- [9. Notes on the course slide](#9-notes-on-the-course-slide)
- [10. Quick revision](#10-quick-revision)
- [References](#references)

## 1. The idea in simple words

Think of the big screen at an airport. It doesn't fly the planes, but everyone can see at a glance what is on time and what is late.

## 2. Automatic and custom dashboards

| | Automatic | Custom |
|---|---|---|
| Who makes it | AWS | You |
| Shows | One AWS service, such as EC2 or Lambda | Anything you choose, such as your whole shop |
| Cost | Free | 3 dashboards free each month (up to 50 metrics each), then paid |

## 3. Create a dashboard

In the console, open **CloudWatch**, then **Dashboards**, then **Create dashboard**, and add **widgets** such as a line graph, a number, a gauge, an alarm status, a log query or text.

You can also keep a dashboard as code. Save this as `shop.json`:

```json
{
  "widgets": [
    {
      "type": "metric",
      "x": 0, "y": 0, "width": 12, "height": 6,
      "properties": {
        "title": "Web server CPU",
        "region": "ap-south-1",
        "view": "timeSeries",
        "stat": "Average",
        "period": 300,
        "metrics": [
          ["AWS/EC2", "CPUUtilization", "InstanceId", "i-1234567890abcdef0"]
        ]
      }
    }
  ]
}
```

```bash
aws cloudwatch put-dashboard --dashboard-name shop-production \
  --dashboard-body file://shop.json
```

`put-dashboard` **replaces** the whole dashboard if the name already exists.

## 4. Many accounts and Regions

- **Many Regions, one account:** nothing to set up. Each widget has its own `region`.
- **Many accounts:** connect them to a **monitoring account** first. Each widget can then have an `accountId`.

| Way to connect accounts | Use it for |
|---|---|
| **Cross-account observability** | Metrics, logs and traces of many accounts, in **one Region**. AWS recommends this one |
| **Cross-account cross-Region console** | Dashboards, metrics and alarms across **Regions**. It doesn't show logs |

## 5. Share a dashboard

Open the dashboard and choose **Actions**, then **Share dashboard**.

| Way | Who can see it | Login |
|---|---|---|
| **Email** | Up to **5** email addresses | Each person sets their own password |
| **Public link** | Anyone who has the link | None |
| **SSO** | Everyone in your company's sign-in system. This shares **all** dashboards in the account | Company login |

- Viewers can't edit the dashboard.
- You can stop sharing at any time, from the same place.
- Sharing is free, but the widgets are still charged at normal CloudWatch rates.
- AWS creates an IAM role and Amazon Cognito resources for sharing. Don't rename or change them by hand.

## 6. What a viewer can really see

> **A viewer can read more than the dashboard shows.** Sharing gives these permissions for the whole account, and they can't be limited to some metrics or servers:
> - **all CloudWatch metrics** in the account
> - the **names and tags of all EC2 instances**
>
> With a public link, everyone who has the link gets this.

So don't share dashboards from an account with sensitive names, tags or business metrics. A safer way is to share from a separate account that holds only what outsiders may see.

Some widgets stay **blank** for viewers until you add permissions to the sharing role:

| Widget | Permission to add |
|---|---|
| Logs Insights results | Logs query permissions, for those log groups only |
| Composite alarms | `cloudwatch:DescribeAlarms` |
| Custom (Lambda) widgets | `lambda:InvokeFunction`, for those functions only |

Metric graphs that show an alarm line are also not visible to viewers.

## 7. Production examples

| Need | Solution |
|---|---|
| **Sale day screen** in the office | A custom dashboard with orders per minute, 5XX errors, CPU and database load |
| **On-call engineer** gets an alert at night | A dashboard with the key graphs, plus a text widget with the steps to follow |
| **A client** wants to see uptime | Share by email, from an account with nothing sensitive in it |
| **A company with 10 accounts** | One monitoring account with a dashboard for all of them |
| **A contractor leaves** | Remove their email, or stop sharing |

## 8. Common problems

| Problem | What to check |
|---|---|
| A viewer sees an empty widget | It is a log, composite alarm, custom widget or alarm graph. See section 6 |
| A new alarm is not visible to viewers | Alarms added after sharing need the sharing policy to be updated |
| "Share" fails | You need permission to create IAM roles and Cognito resources |
| Widget shows no data | Check its Region, account ID and metric name |

## 9. Notes on the course slide

The slide is correct, with three details to add:

| On the slide | Add this |
|---|---|
| Users log in with a "generated username and password" | Each person then sets their **own** password. You can invite up to **5** email addresses |
| Email or public URL | There is a third way: **SSO** |
| Shared dashboards are read-only | True, but a viewer can also **read** all metrics and EC2 names and tags in the account |

## 10. Quick revision

- **Automatic** dashboards are free. The first **3 custom** ones are free too.
- One dashboard can show many Regions and accounts.
- Share by **email** (up to 5), **public link** or **SSO**.
- Shared means read-only, but with access to **all metrics** in the account.
- Log widgets are hidden from viewers by default.

## References

- [CloudWatch dashboards](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/CloudWatch_Dashboards.html)
- [Dashboard sharing](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/cloudwatch-dashboard-sharing.html)
- [AWS blog on sharing and stopping](https://aws.amazon.com/blogs/mt/communicate-monitoring-information-by-sharing-amazon-cloudwatch-dashboards/)
- [Cross-account cross-Region console](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/Cross-Account-Cross-Region.html)
- [Cross-account observability](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/CloudWatch-Unified-Cross-Account.html)
- [CloudWatch pricing](https://aws.amazon.com/cloudwatch/pricing/)
