# AWS X-Ray

**AWS X-Ray** follows one request through all the services of your application. It shows where the request was slow and where it failed.

Related notes: [amazon-cloudwatch.md](amazon-cloudwatch.md), [cloudwatch-insights.md](cloudwatch-insights.md), [aws-health.md](aws-health.md)

Checked against the AWS documentation in December 2026. There was no course slide for this topic.

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. Words to know](#2-words-to-know)
- [3. How it works](#3-how-it-works)
- [4. Sampling](#4-sampling)
- [5. Turn it on](#5-turn-it-on)
- [6. Find a trace](#6-find-a-trace)
- [7. Production example](#7-production-example)
- [8. Common problems](#8-common-problems)
- [9. What has changed since older courses](#9-what-has-changed-since-older-courses)
- [10. Quick revision](#10-quick-revision)
- [References](#references)

## 1. The idea in simple words

Think of parcel tracking. The tracking number stays the same at every stop, so you can see that your parcel waited two days in one warehouse. X-Ray gives each request a tracking number, called a **trace ID**.

## 2. Words to know

| Word | Meaning | Parcel example |
|---|---|---|
| **Trace** | The whole journey of one request | The full tracking page |
| **Segment** | The work done by one service | One warehouse |
| **Subsegment** | A smaller step inside it, such as a database call | Sorting inside the warehouse |
| **Trace map** (older name: service map) | A picture of all services and how they connect | The route map |
| **Annotation** | Extra data you **can** search by, such as an order ID | The label on the box |
| **Metadata** | Extra data you **can't** search by | A note inside the box |

X-Ray names problems by type:

| Name | Meaning | HTTP codes |
|---|---|---|
| **Error** | The caller did something wrong | 4XX |
| **Fault** | The server failed | 5XX |
| **Throttle** | Too many requests | 429 |

## 3. How it works

```text
User ─> API Gateway ─> order Lambda ─> payment service ─> database
             │              │                │               │
             └──────────────┴── same trace ID ───────────────┘
                                   │
                                   ▼
                       X-Ray: trace map and timeline
```

1. The first service gives the request a trace ID.
2. The ID is passed on in the `X-Amzn-Trace-Id` header.
3. Each service reports its own part to X-Ray.
4. X-Ray joins the parts into one timeline.

Traces are kept for **30 days**.

## 4. Sampling

Recording every request would cost too much, so X-Ray records only some of them. The default is the **first request each second, plus 5%** of the rest.

**Example:** at 100 requests per second, about 6 are recorded (1 + 5% of 99).

You can write your own **sampling rules**, for example to record more `POST /checkout` requests and fewer health checks. AWS says you can't change the sampling rate for Lambda functions.

The first 100,000 recorded traces each month are free.

## 5. Turn it on

### Lambda

```bash
aws lambda update-function-configuration \
  --function-name payment --tracing-config Mode=Active
```

The function's role needs the `AWSXRayDaemonWriteAccess` policy. If you turn tracing on in the console, AWS adds the permission for you.

### Your own application on EC2, ECS or EKS

You need two parts:

| Part | Job | Use today |
|---|---|---|
| **Instrumentation** in the app | Creates the trace data | **OpenTelemetry**, or the AWS version of it, **ADOT** |
| **Collector** beside the app | Sends the data to X-Ray | CloudWatch agent or OpenTelemetry Collector |

**OpenTelemetry** is a free, open standard for traces, metrics and logs. It works with many tools, not only AWS. What X-Ray calls a segment, OpenTelemetry calls a **span**.

Add an order ID that you can search by, in Python:

```python
from opentelemetry import trace

span = trace.get_current_span()
span.set_attribute("order_id", "A1001")
span.set_attribute("aws.xray.annotations", ["order_id"])   # makes it searchable
```

Don't put passwords, card numbers or personal data in traces.

## 6. Find a trace

In the CloudWatch console, open **Traces** and use a filter:

| Filter | Finds |
|---|---|
| `responsetime > 5` | Requests that took more than 5 seconds |
| `service("payment") { fault }` | Requests where the payment service failed |
| `annotation[order_id] = "A1001"` | One order |
| `http.url CONTAINS "/checkout"` | Checkout requests |

## 7. Production example

Checkout takes 8 seconds in a shopping app, but CPU looks normal everywhere.

| Step | Tool | What it shows |
|---|---|---|
| 1 | CloudWatch alarm | Checkout is slow |
| 2 | AWS Health | No problem on the AWS side |
| 3 | **X-Ray** | Of 8 seconds, 7 are in the payment service's database call |
| 4 | Database Insights | One SQL query causes most of the load |
| 5 | Logs Insights | Which orders failed |

The team adds an index, and X-Ray shows the database call is fast again. Without X-Ray, they would have had to check every service one by one.

## 8. Common problems

| Problem | What to check |
|---|---|
| No traces | Is tracing on? Does the role have `AWSXRayDaemonWriteAccess`? |
| One request is missing | It was probably not sampled |
| The trace stops in the middle | A service isn't instrumented, or doesn't pass on the trace header |
| Can't search by order ID | It was saved as metadata. Make it an annotation |
| Traces from last quarter are gone | They are kept for only 30 days |

## 9. What has changed since older courses

| In older courses | Today |
|---|---|
| Use the **X-Ray SDK** and **X-Ray daemon** | In **maintenance mode** since 25 February 2026: security fixes only. AWS recommends **OpenTelemetry** |
| **Service map** | Now called **trace map** |
| Separate X-Ray console | Traces and the trace map are in the **CloudWatch** console |

The X-Ray service itself is **not** ending. OpenTelemetry sends its traces to X-Ray. Exam questions may still ask about the SDK, and about the daemon, which listens on **UDP port 2000**.

## 10. Quick revision

- **CloudWatch** says something is wrong. **X-Ray** says where.
- **Trace** is the journey, **segment** is one service, **subsegment** is one step.
- **Annotations** are searchable, **metadata** is not.
- **Sampling:** first request each second, plus 5%.
- **Error** is 4XX, **fault** is 5XX, **throttle** is 429.
- New applications should use **OpenTelemetry**, not the X-Ray SDK.

## References

- [X-Ray concepts](https://docs.aws.amazon.com/xray/latest/devguide/xray-concepts.html)
- [SDK and daemon timeline](https://docs.aws.amazon.com/xray/latest/devguide/xray-sdk-daemon-timeline.html) and [moving to OpenTelemetry](https://docs.aws.amazon.com/xray/latest/devguide/xray-sdk-migration.html)
- [X-Ray daemon](https://docs.aws.amazon.com/xray/latest/devguide/xray-daemon.html)
- [Sampling rules](https://docs.aws.amazon.com/xray/latest/devguide/xray-console-sampling.html)
- [Filter expressions](https://docs.aws.amazon.com/xray/latest/devguide/xray-console-filters.html)
- [X-Ray with Lambda](https://docs.aws.amazon.com/lambda/latest/dg/services-xray.html)
- [CloudWatch pricing](https://aws.amazon.com/cloudwatch/pricing/) (includes X-Ray)
