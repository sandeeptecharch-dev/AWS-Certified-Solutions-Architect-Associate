# AWS Health

**AWS Health** tells you when AWS itself has a problem, or is planning a change, that may affect your resources.

Related notes: [aws-x-ray.md](aws-x-ray.md), [amazon-cloudwatch.md](amazon-cloudwatch.md), [s3-event-notifications-and-eventbridge.md](s3-event-notifications-and-eventbridge.md) (EventBridge)

Checked against the AWS documentation in December 2026. There was no course slide for this topic.

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. Two views](#2-two-views)
- [3. Types of events](#3-types-of-events)
- [4. Alert your team with EventBridge](#4-alert-your-team-with-eventbridge)
- [5. Which Region needs the rule?](#5-which-region-needs-the-rule)
- [6. Many accounts](#6-many-accounts)
- [7. AWS Health API and support plans](#7-aws-health-api-and-support-plans)
- [8. Production examples](#8-production-examples)
- [9. Common problems](#9-common-problems)
- [10. Quick revision](#10-quick-revision)
- [References](#references)

## 1. The idea in simple words

Think of your electricity company.

| Electricity company | AWS Health |
|---|---|
| A public page that shows power cuts in every city | **Service health** |
| A letter to you: "We will replace your meter on Monday" | **Your account health** |

## 2. Two views

Both are in the **AWS Health Dashboard**, which is free and needs no setup.

| | **Service health** | **Your account health** |
|---|---|---|
| Shows | The status of AWS services in all Regions | Events that affect **your** resources |
| Login | Not needed: [health.aws.amazon.com/health/status](https://health.aws.amazon.com/health/status) | AWS account needed |
| Example | "S3 has more errors than usual in Ohio" | "Your instance `i-1234567890abcdef0` will be retired" |
| Older name | Service Health Dashboard | Personal Health Dashboard |

Your account health has four parts: **Open and recent issues**, **Scheduled changes**, **Other notifications**, and an **Event log**. Events are kept for up to **90 days**.

## 3. Types of events

| Category | Meaning | Example |
|---|---|---|
| **Issue** (`issue`) | Something is wrong now | An EC2 problem in your Region |
| **Scheduled change** (`scheduledChange`) | AWS will change something later | EC2 instance retirement, or the end of support for an RDS version |
| **Account notification** (`accountNotification`) | Information about your account | A certificate that needs action |

Each event also says if you must act: `ACTION_REQUIRED`, `ACTION_MAY_BE_REQUIRED` or `INFORMATIONAL`.

## 4. Alert your team with EventBridge

People don't watch a dashboard all day, so send the events to them.

```text
AWS Health ─> EventBridge rule ─> SNS ─> email to the team
                               └─> Lambda ─> fix it automatically
```

This pattern matches every event that needs action. Save it as `health-pattern.json`:

```json
{
  "source": ["aws.health"],
  "detail-type": ["AWS Health Event"],
  "detail": {
    "eventTypeCategory": ["accountNotification", "scheduledChange"],
    "actionability": ["ACTION_REQUIRED"]
  }
}
```

```bash
aws events put-rule --name health-action-required \
  --event-pattern file://health-pattern.json --region ap-south-1

aws events put-targets --rule health-action-required --region ap-south-1 \
  --targets "Id=1,Arn=arn:aws:sns:ap-south-1:111122223333:shop-alerts"
```

The SNS topic's access policy must allow `events.amazonaws.com` to publish to it.

To hear about AWS problems too, make a second rule with `"eventTypeCategory": ["issue"]`, and add `"service": ["EC2", "RDS"]` to limit it to the services you use.

**All customers** can use EventBridge with AWS Health. No paid support plan is needed.

## 5. Which Region needs the rule?

EventBridge rules work in one Region, so this is easy to get wrong.

| You want | Create the rule in |
|---|---|
| Events for a Region you use | That Region |
| Global events, such as **IAM** | **US East (N. Virginia)** |
| A backup, in case your Region has a problem | **US West (Oregon)** too. If you use Oregon itself, its backup is N. Virginia |
| Your account's events from all Regions, with only one rule | **US West (Oregon)**. This doesn't include public events |

With a rule in two Regions you get the same event twice. Use `detail.communicationId` to remove duplicates.

## 6. Many accounts

**Organizational view** shows events from every account in your AWS Organization in one place.

- The organization must have **all features** enabled.
- Turn it on from the management account. AWS recommends giving daily access to a **delegated administrator** account instead.

## 7. AWS Health API and support plans

| | Support plan needed |
|---|---|
| Dashboard | **None** |
| EventBridge events | **None** |
| **AWS Health API** (your own tools read events) | **Business Support+**, **Enterprise Support** or **Unified Operations** |

- Customers who haven't moved to these newer plans can still use the API with the older Business, Enterprise On-Ramp or Enterprise plans.
- Without a plan, the API returns `SubscriptionRequiredException`.

## 8. Production examples

| Event | What the team does |
|---|---|
| **EC2 instance retirement:** the hardware is failing | An alert arrives days before. The team stops and starts the instance at night, which moves it to new hardware |
| **RDS version end of support** | The team plans the upgrade weeks early, and tests it first |
| **The site is down** and all your graphs look strange | AWS Health shows an issue in your Region. The team moves traffic to another Region instead of searching their own code |
| **A company with 20 accounts** | One organizational view, so no account's notice is missed |

> **Stop and start** moves an EBS-backed instance to new hardware. A **reboot** doesn't. Stopping also loses instance store data and changes the public IP address, unless you use an Elastic IP.

## 9. Common problems

| Problem | What to check |
|---|---|
| The EventBridge rule never runs | Is it in the right Region? Is the source exactly `aws.health`? |
| The rule runs but no email comes | Check the SNS topic policy, and confirm the email subscription |
| No IAM events | Create a rule in US East (N. Virginia) |
| The API gives `SubscriptionRequiredException` | It needs a paid support plan. Use EventBridge instead |
| Service health looks fine but your app is down | The problem may be yours. Check CloudWatch and X-Ray |

## 10. Quick revision

- **CloudWatch** watches your resources, **X-Ray** follows your requests, **AWS Health** reports on AWS itself.
- **Service health** is public. **Your account health** is about your resources.
- Three categories: **issue**, **scheduled change**, **account notification**.
- **EventBridge** sends alerts, and is free for all customers.
- Global events need a rule in **N. Virginia**.
- Only the **API** needs a paid support plan.

## References

- [What is AWS Health?](https://docs.aws.amazon.com/health/latest/ug/what-is-aws-health.html) and [concepts](https://docs.aws.amazon.com/health/latest/ug/aws-health-concepts-and-terms.html)
- [EventBridge rules for AWS Health](https://docs.aws.amazon.com/health/latest/ug/creating-event-bridge-events-rule-for-aws-health.html), [choosing a Region](https://docs.aws.amazon.com/health/latest/ug/choosing-a-region.html) and [event format](https://docs.aws.amazon.com/health/latest/ug/aws-health-events-eventbridge-schema.html)
- [Events across accounts](https://docs.aws.amazon.com/health/latest/ug/aggregate-events.html)
- [AWS Health API](https://docs.aws.amazon.com/health/latest/APIReference/Welcome.html)
- [EC2 instance retirement](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/instance-retirement.html)
