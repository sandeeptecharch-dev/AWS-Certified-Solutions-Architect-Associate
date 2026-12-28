# CloudWatch Insights

**CloudWatch Insights** is a family of features. Each one gives you a ready-made, detailed view of one kind of workload: containers, Lambda, applications, databases, or the top sources in your logs.

Related notes: [amazon-cloudwatch.md](amazon-cloudwatch.md), [cloudwatch-logs.md](cloudwatch-logs.md) (Logs Insights), [aws-x-ray.md](aws-x-ray.md)

Checked against the AWS documentation in December 2026.

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. Which one do I need?](#2-which-one-do-i-need)
- [3. Container Insights](#3-container-insights)
- [4. Lambda Insights](#4-lambda-insights)
- [5. Application Insights](#5-application-insights)
- [6. Database Insights](#6-database-insights)
- [7. Contributor Insights](#7-contributor-insights)
- [8. Production examples](#8-production-examples)
- [9. Common problems](#9-common-problems)
- [10. Corrections to the course slide](#10-corrections-to-the-course-slide)
- [11. Quick revision](#11-quick-revision)
- [References](#references)

## 1. The idea in simple words

Normal CloudWatch metrics are like a general doctor, who can tell you that you have a fever. Each Insights feature is a **specialist**, who can tell you exactly what is wrong in one area.

## 2. Which one do I need?

| Feature | Watches | Question it answers |
|---|---|---|
| **Container Insights** | ECS, EKS, Kubernetes on EC2 | Which pod is using too much memory? |
| **Lambda Insights** | Lambda functions | Is my function short of memory? Is it slow to start? |
| **Application Insights** | A whole application, such as EC2 + load balancer + database | What is wrong with my application? |
| **Database Insights** | RDS and Aurora | Which SQL query is slowing the database? |
| **Contributor Insights** | Logs | Which IP address causes the most errors? |

You must turn on or set up each one, and most add to your bill. **Logs Insights** is different: it is the query tool for searching logs.

## 3. Container Insights

It shows CPU, memory, disk and network for each cluster, node, service, pod and container.

### ECS

```bash
# One existing cluster
aws ecs update-cluster-settings --cluster shop-cluster \
  --settings name=containerInsights,value=enhanced
```

`enhanced` gives more detail, down to each container. The older value `enabled` gives less.

### EKS

First give the CloudWatch agent an IAM role with `CloudWatchAgentServerPolicy`. The [quick start](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/container-insights-eks-otel-quickstart.html) shows this step. Then install the add-on:

```bash
aws eks create-addon --cluster-name shop-cluster \
  --addon-name amazon-cloudwatch-observability \
  --configuration-values '{"otelContainerInsights":{"enabled":true}}'
```

For EKS, AWS now recommends the **OpenTelemetry** version (OTel Container Insights), which the command above turns on. The older "Enhanced Container Insights (Classic)" is in maintenance mode.

## 4. Lambda Insights

| Metric | What it tells you |
|---|---|
| `memory_utilization` | How much of the function's memory is used (%) |
| `init_duration` | How long a cold start takes |
| `cpu_total_time` | CPU time used |
| `total_network` | Data sent and received |
| `tmp_used` | Space used in `/tmp` |

**Cold start:** Lambda has to prepare a new environment before it can run your code, so that request is slower.

To turn it on, give the function's role permission, then add the Lambda Insights **layer**:

```bash
aws iam attach-role-policy --role-name payment-function-role \
  --policy-arn arn:aws:iam::aws:policy/CloudWatchLambdaInsightsExecutionRolePolicy

aws lambda update-function-configuration --function-name payment \
  --layers "arn:aws:lambda:ap-south-1:580247275435:layer:LambdaInsightsExtension:<version>"
```

- Find the latest `<version>` for your Region in the AWS documentation. The console switch is easier for practice.
- `--layers` **replaces** the whole list, so include any layers the function already has.

## 5. Application Insights

You give it a **resource group** (the AWS resources of one application). It then:

1. Finds the resources and sets up useful metrics, logs and alarms.
2. Looks for problems, such as high latency or errors in the logs.
3. Groups related signs into **one problem** and makes a dashboard for it.
4. Can notify you through SNS, and creates an OpsItem in Systems Manager.

It works well for EC2, EBS and load balancer applications, especially .NET, SQL Server and SAP. It also supports RDS, Lambda, DynamoDB, SQS, SNS, S3, API Gateway, Step Functions, ECS and EKS.

The feature itself is free. You pay for the metrics, logs and alarms it creates.

## 6. Database Insights

The main number is **DB load**: how many sessions are busy in the database at one time. You can split it in two useful ways:

- **By SQL:** which query is causing the load
- **By wait:** what the queries are waiting for, such as disk, CPU or a lock

| | Standard mode | Advanced mode |
|---|---|---|
| See the top causes of DB load | Yes | Yes |
| Detailed history | 7 days free, 1 to 24 months paid | 1 to 24 months included |
| Slow query analysis | No | Yes (send the database logs to CloudWatch) |
| View many databases together | No | Yes |
| Execution plans and lock analysis | No | Yes, for some engines |
| Price | Free with 7 days | Paid, by database size |

> **Performance Insights** was the older name you will see in many courses. AWS ended it on 31 July 2026 and moved its users to Database Insights.

It also supports PostgreSQL that you run yourself on EC2.

## 7. Contributor Insights

It reads your logs and makes a "top list", such as the top 10 IP addresses. You write a **rule** that says what to count. This rule counts 5XX errors for each IP address:

```json
{
  "Schema": { "Name": "CloudWatchLogRule", "Version": 1 },
  "LogGroupNames": ["/shop/api-access"],
  "LogFormat": "JSON",
  "Contribution": {
    "Keys": ["$.ip"],
    "Filters": [
      { "Match": "$.status", "GreaterThan": 499 }
    ]
  },
  "AggregateOn": "Count"
}
```

```bash
aws cloudwatch put-insight-rule --rule-name top-error-ips \
  --rule-state ENABLED --rule-definition file://top-error-ips.json
```

- **Keys** is who to count. Use up to 4 keys, such as IP and URL together.
- Use `"AggregateOn": "Sum"` with `ValueOf` to add up a number, such as bytes sent.
- Logs must be **JSON** or **Common Log Format**. `$.ip` and `$.status` must match the names in your own logs, and `status` must be a number.
- It reads only **new** logs, from after you create the rule.
- You pay for each rule and each matching log line, so avoid wide names such as `/shop/*`.

## 8. Production examples

| Problem | Feature | What it shows |
|---|---|---|
| Pods in EKS restart again and again | Container | The `payment` pod reaches its memory limit |
| A Lambda function is slow in the morning | Lambda | High `init_duration`, so cold starts are the cause |
| A .NET site on EC2 is slow | Application | One problem that links high latency to SQL Server errors |
| Checkout is slow on sale day | Database | One query without an index causes most of the DB load |
| The site is flooded with requests | Contributor | One IP address sends most of them. Block it with AWS WAF |

## 9. Common problems

| Problem | What to check |
|---|---|
| No container data on EKS | Is the add-on `ACTIVE`? Does the agent have its IAM role? |
| No Lambda Insights data | Check the role policy and the layer. A function in a private subnet also needs a path to CloudWatch Logs |
| Contributor Insights shows nothing | Wait for new logs, and check that field names match exactly, including capital letters |
| Can't see slow queries in Database Insights | Use Advanced mode, and send the database logs to CloudWatch |
| High bill | Turn these on for production first, not for every test cluster |

## 10. Corrections to the course slide

| On the slide | Correct |
|---|---|
| Lambda Insights shows **concurrency** | It is not in the Lambda Insights metric list. Use `ConcurrentExecutions` in the normal `AWS/Lambda` metrics |
| Contributor Insights finds top contributors in **logs/metrics** | Its rules read **logs** |
| Application Insights is best for EC2 + EBS + ELB | Fair, but it also supports Lambda, containers, RDS and more |

## 11. Quick revision

- **Container:** ECS, EKS, Kubernetes. EKS now uses the OpenTelemetry version.
- **Lambda:** memory, CPU and cold starts. Needs a layer and a role policy.
- **Application:** finds problems in a whole application.
- **Database:** DB load, waits and SQL. It replaced Performance Insights.
- **Contributor:** top list from logs.
- **Logs Insights** is only for searching logs.

## References

- Container Insights: [ECS setup](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/deploy-container-insights-ECS-cluster.html) and [EKS with OpenTelemetry](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/container-insights-eks-otel.html)
- Lambda Insights: [metrics](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/Lambda-Insights-metrics-lambda-functions.html) and [setup](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/Lambda-Insights-Getting-Started-cli.html)
- [Application Insights](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/appinsights-what-is.html)
- [Database Insights](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/Database-Insights.html)
- Contributor Insights: [create a rule](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/ContributorInsights-CreateRule.html) and [rule syntax](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/ContributorInsights-RuleSyntax.html)
- [CloudWatch pricing](https://aws.amazon.com/cloudwatch/pricing/)
