# AWS Billing and Cost Management

These are the AWS tools that help you **estimate** a cost before you build, **see** what you spent, and **control** what you spend next.

Related notes: [amazon-cloudwatch.md](amazon-cloudwatch.md) (alarms), [s3-storage-classes.md](s3-storage-classes.md) and [s3-lifecycle.md](s3-lifecycle.md) (cheaper storage)

Checked against the AWS documentation in December 2026. Prices can change, so check them before you rely on them.

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. Which tool answers which question?](#2-which-tool-answers-which-question)
- [3. AWS Pricing Calculator](#3-aws-pricing-calculator)
- [4. Billing dashboard and Bills page](#4-billing-dashboard-and-bills-page)
- [5. Cost Explorer](#5-cost-explorer)
- [6. Data Exports](#6-data-exports)
- [7. Free Tier](#7-free-tier)
- [8. Billing alarm](#8-billing-alarm)
- [9. AWS Budgets](#9-aws-budgets)
- [10. Cost allocation tags](#10-cost-allocation-tags)
- [11. Cost Optimization Hub](#11-cost-optimization-hub)
- [12. Production example](#12-production-example)
- [13. Common problems](#13-common-problems)
- [14. Quick revision](#14-quick-revision)
- [References](#references)

## 1. The idea in simple words

Think of the money you spend at home.

| At home | AWS tool |
|---|---|
| You add up prices before you go shopping | **Pricing Calculator** |
| The monthly bill | **Bills page** |
| "Why was electricity so high in May?" | **Cost Explorer** |
| Every receipt, line by line | **Data Exports** |
| "Tell me when I have spent $100" | **Billing alarm** |
| A monthly limit for food and another for travel | **Budgets** |
| Labels that show who spent the money | **Cost allocation tags** |
| "Use LED bulbs and save $5 a month" | **Cost Optimization Hub** |

## 2. Which tool answers which question?

| Question | Tool | When |
|---|---|---|
| What will my architecture cost? | Pricing Calculator | Before you build |
| What is my bill this month? | Billing dashboard, Bills page | After you spend |
| Which service or Region costs the most? | Cost Explorer | After you spend |
| Can I query every line of the bill? | Data Exports | After you spend |
| How much of my free usage is left? | Free Tier page | While you spend |
| Can AWS warn me? | Billing alarm, Budgets | While you spend |
| Which team or project spent it? | Cost allocation tags | While you spend |
| How can I pay less? | Cost Optimization Hub | All the time |

The Pricing Calculator is a public website, and the billing alarm is in **CloudWatch**. The other tools are in the **Billing and Cost Management** console.

**Who can open it?** An IAM user or role can't see billing pages by default, even with an admin policy. The **root user** must first turn on **IAM access to billing** (once per account). The user or role also needs an IAM policy that allows billing.

## 3. AWS Pricing Calculator

[calculator.aws](https://calculator.aws/#/estimate) estimates the cost **before** you create anything. It is free, and it doesn't need an AWS account.

1. Choose **Add service**, for example Amazon EC2.
2. Choose the **Region**, because prices are different in each Region.
3. Enter the details: instance type, number of instances, storage, data transfer.
4. Repeat for each service, then read the total.
5. Use **Export** to download it, or **Share** to get a link.

The estimate in the course slide, in US East (Ohio):

| Service | Monthly cost |
|---|---|
| Amazon EC2 | $163.18 |
| Amazon S3 | $32.54 |
| Amazon RDS for PostgreSQL | $166.26 |
| **Total for one month** | **$361.98** |
| **Total for 12 months** | **$4,343.76** |

- The estimate is only as good as your numbers. Data transfer is easy to forget. **Tax isn't included.**
- A share link is **public**, so anyone who has it can open the estimate. New links work for **one year**.

There is a second calculator **inside the console**. It needs an account, and can use your own discounts and past usage.

| | **Public calculator** | **Console calculator** |
|---|---|---|
| AWS account | Not needed | Needed |
| Prices | Public prices | Public prices, or prices after your discounts |
| Price of the tool | Free | Workload estimates are free. Five bill estimates a month are free, then $2 each |

## 4. Billing dashboard and Bills page

The home page of the Billing and Cost Management console shows a quick summary: the cost this month, the cost breakdown, top trends and ways to save.

The **Bills** page shows the full bill for one month.

| Tab | Shows |
|---|---|
| **Charges by service** | Cost of EC2, S3, RDS and so on |
| **Charges by account** | Cost of each account in your AWS Organization |
| **Invoices** | PDF invoices to download |
| **Savings** | What you saved with Savings Plans, credits and discounts |
| **Taxes by service** | Cost before and after tax |

**Pending** means the month is still open and the amount is an estimate. **Issued** means the bill is final.

## 5. Cost Explorer

Cost Explorer draws **graphs** of your cost. Use it to find out **why** the bill changed.

- **Group by** service, Region, account, usage type or tag.
- **Filter**, for example only EC2 in Mumbai.
- See the current month and up to the last **13 months**, by day or by month.
- See a **forecast** for up to the next **18 months**.

> The Cost Explorer product page says 12 months for both. The numbers above are from the user guide.

| Good to know | |
|---|---|
| First use | You must enable it once. The current month appears in about 24 hours, older months take a few days more. You can't disable it later |
| Freshness | Data is updated at least once every 24 hours, so it isn't live |
| Price | Free in the console. The API and CLI cost **$0.01 per request**. Hourly data also costs extra |

The same data from the CLI (one request, so $0.01). The end date isn't included:

```bash
aws ce get-cost-and-usage \
  --time-period Start=2026-11-01,End=2026-12-01 \
  --granularity MONTHLY \
  --metrics UnblendedCost \
  --group-by Type=DIMENSION,Key=SERVICE
```

**Production example:** the bill went up by $400. Group by **service**: EC2-Other went up. Group by **usage type**: it is NAT Gateway data. The app was reading S3 through the NAT Gateway, so the team adds a free **S3 gateway endpoint**.

## 6. Data Exports

Data Exports sends the **most detailed** cost data to your **S3 bucket**. Each row can show one resource for one hour.

```text
Data Exports ─> S3 bucket ─┬─> Athena       (query with SQL)
                           ├─> Redshift     (data warehouse)
                           └─> Quick Sight  (graphs and dashboards)
```

| Export type | Use |
|---|---|
| **Standard data export** | You choose the table and columns: **CUR 2.0**, FOCUS, cost optimization recommendations or carbon emissions |
| **Cost and usage dashboard** | A ready-made dashboard in Quick Sight |
| **Legacy data export** | The older Cost and Usage Report (CUR) |

- Files are **Parquet** or compressed **CSV**. Use Parquet for Athena. CSV also opens in Excel.
- Cost exports are refreshed at least once a day.
- You pay for the S3 storage, and for Athena, Redshift or Quick Sight if you use them.
- **FOCUS** is a common format for bills from different cloud providers.

> **Two corrections to the slide**
>
> - The slide says "Legacy: Cost and Usage Report 2.0". **CUR 2.0 is the new, recommended one.** The older **CUR** is the legacy one.
> - **QuickSight** is now called **AWS Quick Sight**, and is part of **AWS Quick** (renamed November 2026). Many pages still show the older name.

## 7. Free Tier

The **Free Tier** page in the Billing console shows how much free usage you have used.

New customers now get **credits**:

- **$100** when you create the account, and up to **$100 more** for completing activities. Credits also expire, usually 6 to 12 months after you create the account. Check the date on the **Credits** page.

| | **Free plan** | **Paid plan** |
|---|---|---|
| Can you be charged? | No | Yes, after the credits are used |
| Services | Only some | All |
| Ends | After **6 months**, or when the credits finish, whichever is first | Doesn't end |

> When the free plan ends, **the account closes** and you lose access to your resources. You have **90 days** to upgrade to the paid plan. After that, AWS deletes the account and everything in it.

**Joining an AWS Organization** upgrades a free plan to a paid plan automatically, and then you can be charged.

AWS sends an email when you pass **85%** of a Free Tier limit. This is on by default, except for the management account of an organization, which must turn it on.

## 8. Billing alarm

A billing alarm is a **CloudWatch alarm** on your total estimated charges. Example: send an email when this month's cost goes over **$100**.

```text
EstimatedCharges metric > 100 ─> CloudWatch alarm ─> SNS topic ─> email
```

1. In **Billing Preferences**, edit **Alert preferences** and turn on **Receive CloudWatch Billing Alerts**. Wait about 15 minutes.
2. Change the Region to **US East (N. Virginia)**. Billing metrics are only there, but they include the cost of **all** Regions.
3. Create an SNS topic in that Region, and **confirm** the email subscription.
4. Create the alarm:

```bash
aws cloudwatch put-metric-alarm --region us-east-1 \
  --alarm-name monthly-bill-over-100 \
  --namespace AWS/Billing --metric-name EstimatedCharges \
  --dimensions Name=Currency,Value=USD \
  --statistic Maximum --period 21600 --evaluation-periods 1 \
  --threshold 100 --comparison-operator GreaterThanThreshold \
  --alarm-actions arn:aws:sns:us-east-1:111122223333:billing-alerts
```

- It uses the charges **so far**. It doesn't predict the end of the month.
- It **only warns you**. Your resources keep running, and keep costing money.

## 9. AWS Budgets

You set a limit, and AWS tells you when you pass it, or when you are **likely** to pass it. Examples from the slide: **$1,000 for EC2** and **$500 for S3** each month.

| Budget type | Warns when |
|---|---|
| **Cost** | You spend too much money |
| **Usage** | You use too much, for example too many EC2 hours |
| **RI or Savings Plans utilization** | You aren't using the discount you paid for |
| **RI or Savings Plans coverage** | Too much of your usage has no discount |
| **AI cost** | You spend too much on Amazon Bedrock, Kiro or AWS Quick |

**Two kinds of alert**

| Alert | Meaning | Example for a $1,000 budget |
|---|---|---|
| **Actual** | You have already spent it | "You have spent $800" |
| **Forecasted** | AWS expects you to spend it by the end of the month | On the 10th: "You will probably reach $1,300" |

Forecasted alerts need about **5 weeks** of past usage, so a new account doesn't get them at first.

**Can a budget stop the spending?** An alert alone can't. But you can add a **budget action**, which runs automatically or after you approve it:

- Apply an **IAM policy** or a service control policy (**SCP**) that blocks new resources.
- **Stop** chosen **EC2** or **RDS** instances in the same account.

An **AI cost budget** can also block new Amazon Bedrock requests at the limit.

> Don't use an automatic stop on **production** servers, because your website would go down. Use it for dev and test accounts. Also, Auto Scaling replaces an instance that a budget action stops.

**Delay:** normal budgets are updated up to three times a day, 8 to 12 hours apart. You can pass the limit before the alert arrives, so set the first alert at 50% or 80%, not 100%.

**Price:** budgets and alerts are free. The first two budgets **with actions** are free, then each costs $0.10 a day.

| | **Billing alarm** | **Budgets** |
|---|---|---|
| Where | CloudWatch, N. Virginia | Billing and Cost Management console |
| Checks | Charges so far | Charges so far **and forecast** |
| Limit for one team or tag | No | Yes |
| Can take action on resources | Not by itself | Yes, with budget actions |
| Best for | One simple warning | Most teams |

## 10. Cost allocation tags

A **tag** is a label on a resource, such as `Environment = Dev`. A **cost allocation tag** lets you see your cost by that label.

| Type | Made by | Example in the billing data |
|---|---|---|
| **AWS-generated** | AWS | `aws:createdBy` (who created the resource) |
| **User-defined** | You | `user:Environment = Dev`, `user:Owner = payments-team` |

You type only `Environment`. AWS adds the `user:` part in the billing data.

1. **Add the tags** to your resources. **Tag Editor** can tag many resources at once.
2. **Activate** them: Billing console, then **Cost allocation tags**, then **Activate**. In an organization, only the **management account** can do this.
3. Wait. Tags can take up to **24 hours** to appear, and up to 24 hours more to activate.
4. In Cost Explorer, **group by** the tag.

**What about past costs?** Normally you see the tag only from the time you activate it. **Backfill** can turn it on for up to the **previous 12 months**, but only for the time when the resource **already had the tag**.

| The `Project` tag | Result after a backfill from January |
|---|---|
| January to May: the resource had no tag | Cost stays **untagged** |
| June: tag added to the resource. November: tag activated | Cost from **June** shows the tag |

- So tag everything from the **first day**, even if you activate the tag later.
- `aws:createdBy` works only for some services and Regions, and AWS may miss some resources.
- The slide uses an email as the owner. A **team name** is safer, because tags shouldn't hold personal data, and people change jobs.

## 11. Cost Optimization Hub

It collects ways to **save money** from all your accounts and Regions in one list, with the estimated saving for each.

| Recommendation | Example |
|---|---|
| **Rightsizing** | "This EC2 instance uses 5% CPU. Use a smaller one" |
| **Delete idle resources** | "Nobody uses this EBS volume" |
| **Savings Plans** | "Promise to spend $2 an hour for 1 year and pay less" |
| **Reserved Instances (RIs)** | "Reserve this RDS database for 1 year and pay less" |

- It covers **EC2, Auto Scaling groups, EBS, Lambda, ECS on Fargate, RDS, Aurora storage, DynamoDB, ElastiCache, NAT Gateway** and more.
- The rightsizing and idle advice comes from **AWS Compute Optimizer**, so **opt in to both**. The first results can take 24 hours.
- It doesn't count the same saving twice. If you can stop an instance or make it smaller, it counts only the bigger saving.
- There is no additional charge.
- It only **recommends**. You make the change.

| | **Savings Plans** | **Reserved Instances** |
|---|---|---|
| You promise | An amount of money **per hour** | A certain **type of instance** |
| For | 1 or 3 years | 1 or 3 years |
| Good for | Compute that may change: EC2, Fargate, Lambda | Steady databases, such as RDS |

> You pay for the whole 1 or 3 years, even if you stop using the servers. **Rightsize first**, then buy.

## 12. Production example

An online shop has a **dev** and a **production** account.

| Step | Tool | What the team does |
|---|---|---|
| 1 | Pricing Calculator | Estimates $360 a month, and gets approval |
| 2 | Cost allocation tags | Tags everything with `Environment`, `Project` and `Owner` |
| 3 | Budgets | Production: alerts at 80% actual and 100% forecasted. Dev: a budget action stops EC2 at the limit |
| 4 | Billing alarm | One simple warning for the total bill |
| 5 | Cost Explorer | Checks the cost by service and by tag every Monday |
| 6 | Cost Optimization Hub | Each month, makes big servers smaller and deletes unused volumes |
| 7 | Data Exports | The finance team builds a report for each project |

## 13. Common problems

| Problem | What to check |
|---|---|
| An IAM admin can't see the bill | Has the root user turned on IAM access to billing? Does the admin also have a billing policy? |
| No **Billing** metric in CloudWatch | Turn on billing alerts, and change the Region to N. Virginia |
| The alarm works but no email comes | Confirm the SNS email subscription |
| No forecasted budget alert | The account needs about 5 weeks of usage |
| A budget action stopped an instance, but a new one started | Auto Scaling replaced it |
| A tag doesn't appear in Cost Explorer | Is it activated? Did you wait 24 hours? |
| Old costs are untagged after a backfill | The resource didn't have the tag at that time |
| The bill is higher than the estimate | Check data transfer, NAT Gateway, snapshots and tax |

## 14. Quick revision

- **Before:** Pricing Calculator. **After:** Bills, Cost Explorer, Data Exports. **Control:** billing alarm, Budgets, tags, Cost Optimization Hub.
- The public **Pricing Calculator** needs no AWS account.
- **Cost Explorer** = graphs. **Data Exports** = every line, in S3.
- **CUR 2.0** is the new one. **CUR** is the legacy one.
- **Billing alarm** = CloudWatch, **N. Virginia**, charges so far.
- **Budgets** = actual **and forecasted** alerts. Only **budget actions** can stop something.
- Tags must be **activated**. Backfill covers up to 12 previous months, if the tag was already there.
- **Rightsize first**, then buy Savings Plans or RIs.

## References

- Pricing Calculator: [public](https://docs.aws.amazon.com/pricing-calculator/latest/userguide/what-is-pricing-calculator.html), [share links](https://docs.aws.amazon.com/pricing-calculator/latest/userguide/save-share-estimate.html) and [console version](https://docs.aws.amazon.com/cost-management/latest/userguide/pricing-calculator.html)
- [Understanding your bill](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/getting-viewing-bill.html) and [access to billing](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/control-access-billing.html)
- [Cost Explorer](https://docs.aws.amazon.com/cost-management/latest/userguide/ce-what-is.html) and [its prices](https://aws.amazon.com/aws-cost-management/aws-cost-explorer/pricing/)
- [Data Exports](https://docs.aws.amazon.com/cur/latest/userguide/what-is-data-exports.html) and [the AWS Quick name change](https://aws.amazon.com/about-aws/whats-new/2026/11/amazon-quick-aws-quick/)
- Free Tier: [plans](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/free-tier-plans.html), [tracking](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/tracking-free-tier-usage.html) and [questions](https://aws.amazon.com/free/free-tier-faqs/)
- [Billing alarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/monitor_estimated_charges_with_cloudwatch.html)
- [Budgets](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-managing-costs.html), [best practices](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-best-practices.html), [budget actions](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-controls.html) and [prices](https://aws.amazon.com/aws-cost-management/aws-budgets/pricing/)
- [Cost allocation tags](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/cost-alloc-tags.html), [backfill](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/cost-allocation-backfill.html) and [`aws:createdBy`](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/aws-tags.html)
- [Cost Optimization Hub](https://docs.aws.amazon.com/cost-management/latest/userguide/cost-optimization-hub.html) and [getting started](https://docs.aws.amazon.com/cost-management/latest/userguide/coh-getting-started.html)
