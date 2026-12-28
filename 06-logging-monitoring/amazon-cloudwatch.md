# Amazon CloudWatch

**Amazon CloudWatch** is the monitoring service of AWS. It collects metrics and logs, shows them on dashboards, and raises alarms that can alert you or take action.

Related notes: [s3-event-notifications-and-eventbridge.md](s3-event-notifications-and-eventbridge.md), [s3-server-access-logs.md](s3-server-access-logs.md), [elastic-beanstalk.md](elastic-beanstalk.md)

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. How CloudWatch works](#2-how-cloudwatch-works)
- [3. CloudWatch features](#3-cloudwatch-features)
- [4. Metrics](#4-metrics)
- [5. Custom metrics](#5-custom-metrics)
- [6. Metric Streams](#6-metric-streams)
- [7. Logs and Logs Insights](#7-logs-and-logs-insights)
- [8. Alarms](#8-alarms)
- [9. Composite alarms](#9-composite-alarms)
- [10. Production examples](#10-production-examples)
- [11. Common problems](#11-common-problems)
- [12. Corrections to the course slides](#12-corrections-to-the-course-slides)
- [13. Quick revision](#13-quick-revision)
- [References](#references)

## 1. The idea in simple words

Think of a car.

| In a car | In CloudWatch |
|---|---|
| Speed and fuel readings | **Metrics:** numbers measured over time |
| The trip record | **Logs:** lines of text that say what happened |
| The panel in front of the driver | **Dashboard** |
| The warning light | **Alarm** |

## 2. How CloudWatch works

```text
EC2, EBS, S3, other AWS services ──┐                      ┌─> SNS --> email
                                   ├─> CloudWatch ─> Alarm┼─> Lambda
Your own servers                   │   metrics + logs     └─> Auto Scaling
(with the CloudWatch agent) ───────┘        │
                                            └─> Dashboards
```

1. AWS services send their metrics to CloudWatch.
2. Your own data center servers send metrics and logs through the **CloudWatch agent**, a small program you install on them.
3. Dashboards show the data.
4. Alarms watch the data and act when something is wrong.

## 3. CloudWatch features

| Feature | What it does |
|---|---|
| **Metrics** | Stores numbers over time |
| **Metric Streams** | Sends metrics continuously to other places |
| **Alarms** | Alerts you or takes action |
| **Logs** | Stores log lines |
| **Logs Insights** | Searches logs with queries |
| **Dashboards** | Shows metrics and logs on one page |
| **Synthetics** | Runs scripts (canaries) that test your site like a user would |
| **RUM** (real user monitoring) | Measures what real users experience in the browser |
| **Anomaly detection** | Learns the normal range and flags unusual values |
| **CloudWatch Events** | Now called **Amazon EventBridge** |
| **ServiceLens** | Its map is now part of the **X-Ray trace map** |

## 4. Metrics

| Term | Meaning | Example |
|---|---|---|
| **Metric** | A value measured over time | `CPUUtilization` |
| **Namespace** | The group a metric belongs to | `AWS/EC2` |
| **Dimension** | A name and value that says which resource it is (up to 30 per metric) | `InstanceId=i-1234567890abcdef0` |
| **Statistic** | How values are combined over a period | Average, Sum, Minimum, Maximum, p95 |

**p95** is a percentile: 95% of the values are lower than it. It shows slow requests that an average hides.

### Useful metrics

| Service | Namespace | Metrics |
|---|---|---|
| EC2 | `AWS/EC2` | `CPUUtilization`, `NetworkIn`, `NetworkOut`, `EBSReadOps` |
| EBS | `AWS/EBS` | `VolumeReadOps`, `VolumeWriteOps` |
| S3 storage | `AWS/S3` | `BucketSizeBytes`, `NumberOfObjects` (once a day, free) |
| S3 requests | `AWS/S3` | `AllRequests`, `GetRequests` (you must turn these on, and they are charged like custom metrics) |
| Application Load Balancer | `AWS/ApplicationELB` | `HTTPCode_ELB_5XX_Count`, `HTTPCode_Target_5XX_Count` |

> **Memory and disk space are not in the standard EC2 metrics.** Install the CloudWatch agent to get them, such as `mem_used_percent` and `disk_used_percent` on Linux. They appear in the `CWAgent` namespace.

### Basic and detailed monitoring (EC2)

| | Basic | Detailed |
|---|---|---|
| How often | Every 5 minutes (status checks every 1 minute) | Every 1 minute |
| Turned on | By default | By you |
| Cost | Free | Charged |

```bash
# Turn on detailed monitoring
aws ec2 monitor-instances --instance-ids i-1234567890abcdef0
```

### How long metrics are kept

| Data points every | Kept for |
|---|---|
| Less than 1 minute | 3 hours |
| 1 minute | 15 days |
| 5 minutes | 63 days |
| 1 hour | 455 days (15 months) |

Older data is still there, but with less detail. You can't delete metrics; they expire on their own.

## 5. Custom metrics

AWS can measure your CPU, but it doesn't know how many products you sold. A **custom metric** is a number that your own application sends.

```bash
aws cloudwatch put-metric-data \
  --namespace "Shop/Sales" \
  --metric-name ProductsSold \
  --dimensions Product=product1 \
  --unit Count \
  --value 15
```

- **Namespace:** choose your own name. Don't start it with `AWS/`, which is for AWS services.
- **Timestamp:** if you leave it out, CloudWatch uses the current time. If you set it, it can be at most two weeks in the past or two hours in the future.
- **High resolution:** add `--storage-resolution 1` to store data down to every second. The normal setting is one minute.
- **Cost:** each different set of dimensions is a separate metric, so don't use values such as a customer ID.

### Alarm when sales are low

This alarm goes off when fewer than 10 are sold in 24 hours:

```bash
aws cloudwatch put-metric-alarm \
  --alarm-name low-sales-product1 \
  --namespace "Shop/Sales" --metric-name ProductsSold \
  --dimensions Name=Product,Value=product1 \
  --statistic Sum --period 86400 --evaluation-periods 1 \
  --threshold 10 --comparison-operator LessThanThreshold \
  --treat-missing-data breaching \
  --alarm-actions arn:aws:sns:ap-south-1:111122223333:shop-alerts
```

`breaching` matters here. If nothing is sold, the application sends no data at all, and that is exactly when you want the alarm.

Note that dimensions are written as `Product=product1` in `put-metric-data`, but as `Name=Product,Value=product1` in `put-metric-alarm`.

## 6. Metric Streams

A **metric stream** sends metrics out of CloudWatch continuously, in near real time.

```text
CloudWatch --> Amazon Data Firehose --> S3, Redshift, OpenSearch
                                    └-> Datadog, Dynatrace, New Relic, Splunk, Sumo Logic
```

- Use **filters** to include or exclude namespaces or metrics. One stream can use include filters or exclude filters, not both.
- You pay for the number of metric updates, and for Firehose. Filters keep this cost down.

**Production example:** a company uses Datadog for all its systems. It streams only `AWS/EC2` and `AWS/ApplicationELB`, so the team sees everything in one tool.

## 7. Logs and Logs Insights

| Term | Meaning |
|---|---|
| **Log event** | One log line with its time |
| **Log stream** | Log events from one source, such as one server |
| **Log group** | Log streams that share the same settings, such as `/shop/payment` |

**Logs are kept forever by default.** Set a retention period to control cost:

```bash
aws logs put-retention-policy --log-group-name /shop/payment --retention-in-days 30
```

After that, old logs are usually deleted within 72 hours of expiring.

### Search with Logs Insights

Show the 25 latest errors:

```text
fields @timestamp, @message
| filter @message like /ERROR/
| sort @timestamp desc
| limit 25
```

Count errors for each hour:

```text
filter @message like /ERROR/
| stats count(*) as errorCount by bin(1h)
```

### Raise an alarm from logs

There are two ways:

| Way | How it works |
|---|---|
| **Metric filter** | Counts matching log lines as a metric. You then set a normal alarm on that metric |
| **Log alarm** | Runs a Logs Insights query on a schedule and compares the result with a limit |

A metric filter that counts `ERROR`:

```bash
aws logs put-metric-filter \
  --log-group-name /shop/payment \
  --filter-name payment-errors \
  --filter-pattern 'ERROR' \
  --metric-transformations \
    metricName=PaymentErrors,metricNamespace=Shop/Payment,metricValue=1,defaultValue=0
```

A metric filter only counts logs that arrive **after** you create it. It works only with log groups in the **Standard** log class.

## 8. Alarms

### Three states

| State | Meaning |
|---|---|
| `OK` | The metric is within the limit |
| `ALARM` | The metric has crossed the limit |
| `INSUFFICIENT_DATA` | The alarm has just started, or there isn't enough data |

### Actions

| Action | What it does |
|---|---|
| **SNS** | Sends a notification, such as an email |
| **Lambda** | Runs your code |
| **Auto Scaling** | Adds or removes EC2 instances |
| **EC2** | Stops, terminates, reboots or recovers an instance |
| **Systems Manager** | Creates an OpsItem in OpsCenter, or an incident |

Actions run when the state **changes**. You don't get a new email every minute while the alarm stays on. Auto Scaling actions are the exception: they keep repeating.

### Example: CPU above 80% for 10 minutes

```bash
aws cloudwatch put-metric-alarm \
  --alarm-name CPU_Alarm \
  --namespace AWS/EC2 --metric-name CPUUtilization \
  --dimensions Name=AutoScalingGroupName,Value=shop-asg \
  --statistic Average --period 300 --evaluation-periods 2 \
  --threshold 80 --comparison-operator GreaterThanThreshold
```

`--period 300` with `--evaluation-periods 2` means two checks of 5 minutes each. This avoids alerts for a short spike. This alarm has no action of its own, because section 9 uses it in a composite alarm.

### When data is missing

| Setting | Missing data is treated as |
|---|---|
| `missing` (default) | If all data is missing, the state becomes `INSUFFICIENT_DATA` |
| `notBreaching` | Good |
| `breaching` | Bad |
| `ignore` | No change, keep the current state |

## 9. Composite alarms

A **composite alarm** combines other alarms with `AND`, `OR` and `NOT`. It looks at the state of those alarms, not at metrics.

**Why use it?** High CPU alone may be normal in a sale. High CPU **and** errors together mean customers have a problem.

First, create the load balancer alarm (more than 50 errors in 5 minutes):

```bash
aws cloudwatch put-metric-alarm \
  --alarm-name ELB_Alarm \
  --namespace AWS/ApplicationELB --metric-name HTTPCode_ELB_5XX_Count \
  --dimensions Name=LoadBalancer,Value=app/shop-alb/50dc6c495c0c9188 \
  --statistic Sum --period 300 --evaluation-periods 1 \
  --threshold 50 --comparison-operator GreaterThanThreshold \
  --treat-missing-data notBreaching
```

This metric is reported only when there are errors, so no data means no problem. That is why it uses `notBreaching`.

Then combine it with `CPU_Alarm`:

```bash
aws cloudwatch put-composite-alarm \
  --alarm-name Shop_Problem \
  --alarm-rule "ALARM(CPU_Alarm) AND ALARM(ELB_Alarm)" \
  --alarm-actions arn:aws:sns:ap-south-1:111122223333:shop-alerts
```

- **Can do:** SNS, Lambda, OpsCenter items and Incident Manager incidents.
- **Can't do:** Auto Scaling or EC2 actions. Put those on the normal metric alarm.
- The alarms it combines must normally be in the **same account and Region**.
- To reduce noise, put the notification on the composite alarm and leave it off the smaller alarms.

> `HTTPCode_ELB_5XX_Count` counts errors made by the load balancer itself. `HTTPCode_Target_5XX_Count` counts errors returned by your application. Many teams watch both.

## 10. Production examples

| Example | How CloudWatch helps |
|---|---|
| **Sale day:** traffic rises on a shopping app | A CPU alarm makes Auto Scaling add servers. The team is alerted only when load balancer errors rise too |
| **Payments fail:** `ERROR Could not write to database` appears in the logs | A metric filter counts `ERROR`, and an alarm emails the team |
| **Disk is filling up** on a server | The CloudWatch agent sends `disk_used_percent`, and an alarm goes off at 80% |
| **Sales stop** although all servers look healthy | A custom metric alarm shows that fewer than 10 products were sold in 24 hours |
| **A server stops responding** | An alarm on the EC2 status check recovers or reboots the instance |

## 11. Common problems

| Problem | What to check |
|---|---|
| No memory or disk space metrics | Install the CloudWatch agent, and look in the `CWAgent` namespace |
| Alarm stays in `INSUFFICIENT_DATA` | Check that the namespace, metric name and dimensions match exactly |
| Alarm is on but no email comes | Confirm the SNS email subscription, and check the alarm has an action |
| Alarm doesn't run Lambda | Allow `lambda.alarms.cloudwatch.amazonaws.com` to invoke the function |
| Logs cost too much | Set a retention period, and stop sending `DEBUG` logs |
| Too many alerts | Use more evaluation periods, or a composite alarm |
| No S3 request metrics | Turn on request metrics for the bucket |

## 12. Corrections to the course slides

| On the slide | Correct |
|---|---|
| EBS: `DiskReads` and `DiskWrites` | `VolumeReadOps` and `VolumeWriteOps` in `AWS/EBS` |
| S3: `NumberOfRequests` | `AllRequests`, and you must turn on request metrics |
| `NetworkOUT` | `NetworkOut` |
| `AWS/ELB` for load balancers | `AWS/ELB` is for the Classic Load Balancer. An Application Load Balancer uses `AWS/ApplicationELB` |
| Custom metrics can go to "existing" namespaces | Your own existing ones, yes. Don't use names that start with `AWS/` |
| `--timestamp 2026-01-20...` in the command | Works only within two weeks of that date. Leave the timestamp out to use the current time |
| ServiceLens | Its map is now part of the X-Ray trace map |

`EBSReadOps` and `GetRequests` on the "How CloudWatch works" slide are real metric names.

## 13. Quick revision

- **Metrics** are numbers, **logs** are text, **alarms** act.
- **Namespace** is the group. **Dimension** is which resource.
- **EC2:** basic is 5 minutes and free, detailed is 1 minute and charged.
- **Memory and disk space** need the CloudWatch agent.
- **Custom metric:** `put-metric-data`, in your own namespace.
- **Metric Streams** go through Data Firehose.
- **Logs** are kept forever unless you set retention.
- **Alarm states:** `OK`, `ALARM`, `INSUFFICIENT_DATA`.
- **Composite alarm** combines alarms to reduce noise, but can't scale or act on EC2.

## References

- [Metrics concepts](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/cloudwatch_concepts.html)
- [EC2 metrics](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/viewing_metrics_with_cloudwatch.html) and [detailed monitoring](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/manage-detailed-monitoring.html)
- [EBS metrics](https://docs.aws.amazon.com/ebs/latest/userguide/using_cloudwatch_ebs.html)
- [S3 metrics](https://docs.aws.amazon.com/AmazonS3/latest/userguide/metrics-dimensions.html)
- [Application Load Balancer metrics](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-cloudwatch-metrics.html)
- [CloudWatch agent metrics](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/metrics-collected-by-CloudWatch-agent.html)
- [put-metric-data](https://docs.aws.amazon.com/cli/latest/reference/cloudwatch/put-metric-data.html)
- [Metric Streams](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/CloudWatch-Metric-Streams.html)
- [Log groups and retention](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/Working-with-log-groups-and-streams.html)
- [Metric filters](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/MonitoringLogData.html)
- [Alarming on logs](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/Alarm-On-Logs.html)
- [Alarm actions](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarm-actions.html)
- [Missing data](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarms-and-missing-data.html)
- [Composite alarms](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarm-combining.html)
- [X-Ray trace map](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/servicelens_service_map.html)
