# AWS Edge Network and Global Accelerator

AWS has its own fast network around the world. Edge services bring users onto this network at a place near them, so that the connection is faster and more stable.

Related notes: [amazon-cloudfront.md](amazon-cloudfront.md) (caching near users), [s3-performance-optimization.md](s3-performance-optimization.md) (S3 Transfer Acceleration), [route-53-routing-policies.md](route-53-routing-policies.md) (routing with DNS)

Checked against the AWS documentation in December 2026. The slides only name Global Accelerator, so sections 4 to 7 come from the AWS documentation.

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. With and without the edge network](#2-with-and-without-the-edge-network)
- [3. Four services that use it](#3-four-services-that-use-it)
- [4. AWS Global Accelerator](#4-aws-global-accelerator)
- [5. Global Accelerator or CloudFront?](#5-global-accelerator-or-cloudfront)
- [6. Create an accelerator](#6-create-an-accelerator)
- [7. Pricing](#7-pricing)
- [8. Accelerated Site-to-Site VPN](#8-accelerated-site-to-site-vpn)
- [9. Production example](#9-production-example)
- [10. Common problems](#10-common-problems)
- [11. Quick revision](#11-quick-revision)
- [References](#references)

## 1. The idea in simple words

You drive from a village to a far city.

- **Without the edge network:** you use small roads the whole way, with many signals. Some days there is a traffic jam.
- **With the edge network:** you use a small road for a few minutes, and then join a private highway to the city.

| In the story | In AWS |
|---|---|
| Small roads | The public internet |
| Each signal | A **network hop**: one more router on the way |
| Highway entrance near you | **Edge location** |
| Private highway | **AWS backbone network** |
| City | The AWS **Region** where your app runs |

## 2. With and without the edge network

```text
Without:  User ─> local ISP ─> hop ─> hop ─> hop ─> hop ─> hop ─> AWS Region
With:     User ─> local ISP ─> edge location ══ AWS backbone ══> AWS Region
```

| | Without | With |
|---|---|---|
| Path | Many networks of different companies | Mostly the AWS network |
| Delay (latency) | Higher, and it changes | Lower, and more stable |
| Lost data | More likely | Less likely |

> The user's own internet connection doesn't become faster. AWS improves only the part after the edge location. A user near the Region sees little difference.

## 3. Four services that use it

| Service | Use it for | Example |
|---|---|---|
| **CloudFront** | Websites, images, videos and APIs over HTTP | Product photos for customers in many countries |
| **Global Accelerator** | Any TCP or UDP app, fixed IPs, fast failover | A multiplayer game |
| **S3 Transfer Acceleration** | Uploads to one bucket from far away | Creators in Japan upload videos to a bucket in N. Virginia |
| **Accelerated Site-to-Site VPN** | A stable VPN from an office to AWS | The Singapore office connects to Mumbai |

**Easy way to choose:** many people **download** the same thing: CloudFront. People **upload** to S3: Transfer Acceleration. The app **isn't a website**, or needs **fixed IPs**: Global Accelerator. An **office** connects: accelerated VPN.

## 4. AWS Global Accelerator

It gives your app **two fixed IPv4 addresses** that work everywhere in the world. A user enters the AWS network at a near edge location, and AWS sends the traffic to a healthy endpoint near the user.

```text
User in Delhi  ─┐                                      ┌─> ALB in Mumbai
                ├─> same 2 IPs ─> nearest edge ══ AWS ═┤
User in London ─┘                                      └─> ALB in Ireland
```

**What is anycast?** Normally one IP address means one place. With **anycast**, many edge locations announce the **same** IP address, and the internet takes each user to a near one.

### The parts

| Part | Meaning | Example |
|---|---|---|
| **Accelerator** | The main resource, with the fixed IPs and a DNS name | `a1234567890abcdef.awsglobalaccelerator.com` |
| **Listener** | The port and protocol | TCP 443 |
| **Endpoint group** | One AWS Region | `ap-south-1` |
| **Traffic dial** | Percentage of traffic that the Region accepts | 10% for a test |
| **Endpoint** | What gets the traffic | ALB, NLB, EC2 instance or Elastic IP |
| **Weight** | How to share the traffic between endpoints | 128 and 128 |

The two IPs come from two separate **network zones**. If one address has a problem, the client can use the other.

### Why not only Route 53?

Route 53 can also send users to another Region. But phones and internet providers **remember DNS answers**, so some users keep going to the broken Region. With Global Accelerator the IP never changes. AWS changes the path inside its own network.

- AWS says it can remove an unhealthy endpoint in **less than one minute**.
- **New** connections go to a healthy endpoint. An old connection can stay on the bad endpoint until it closes or times out (340 seconds for TCP, 30 seconds for UDP).

### Two types

| Type | What it does | Use |
|---|---|---|
| **Standard** | Chooses the best healthy endpoint | Almost everything |
| **Custom routing** | **You** choose the exact EC2 instance and port for each user | Put 10 players on the same game server |

Custom routing has no health checks and no failover.

## 5. Global Accelerator or CloudFront?

| | **CloudFront** | **Global Accelerator** |
|---|---|---|
| Keeps copies (cache) | **Yes** | **No** |
| Traffic | HTTP and HTTPS | Any **TCP or UDP** |
| Who answers the user | Often the edge location | Always your app |
| Fixed IPs | Not by default. You can request them | **Yes, always** |
| Can the app be outside AWS? | Yes | Not directly. Put an NLB in front of it |
| Path rules such as `/api/*` | Yes | No. Use an ALB behind it |
| DDoS protection | AWS Shield | AWS Shield |
| WAF | On CloudFront | On the ALB behind it |
| Best for | Websites, images, video, APIs | Games, voice calls, IoT, failover between Regions |

**One line to remember:** CloudFront brings the **content** near the user. Global Accelerator brings the **entrance to the network** near the user.

**Production examples**

| Situation | Choose |
|---|---|
| News website with many photos | CloudFront |
| Game server that uses UDP | Global Accelerator |
| A bank's firewall allows only fixed IPs for your payment API | Global Accelerator |
| React website in S3 | CloudFront |
| App in two Regions that must fail over fast | Global Accelerator |

> **Fixed IPs in CloudFront:** you can now request **Anycast static IPs** for CloudFront too. See [amazon-cloudfront.md](amazon-cloudfront.md#12-what-changed-since-the-slides).

## 6. Create an accelerator

You need a working ALB first. Global Accelerator is a global service, but its CLI commands must use the Region **`us-west-2`**.

```bash
# 1. The accelerator (gives the two fixed IPs)
aws globalaccelerator create-accelerator \
  --name shop-accelerator --ip-address-type IPV4 --region us-west-2

# 2. The listener: HTTPS traffic
aws globalaccelerator create-listener \
  --accelerator-arn <accelerator-arn> \
  --protocol TCP --port-ranges FromPort=443,ToPort=443 --region us-west-2

# 3. The endpoint group: Mumbai, with one ALB
aws globalaccelerator create-endpoint-group \
  --listener-arn <listener-arn> \
  --endpoint-group-region ap-south-1 \
  --endpoint-configurations EndpointId=<alb-arn>,Weight=128 --region us-west-2
```

4. Repeat step 3 for a second Region, such as `eu-west-1`.
5. In Route 53, add an **alias record** from your domain to the accelerator.

> **Be careful when you delete.** If you **disable** an accelerator, you keep its IPs. If you **delete** it, you **lose** them, and every partner must change their firewall again.

## 7. Pricing

| You pay for | Price |
|---|---|
| Each accelerator | **$0.025 an hour**, about $18 for 30 days. **Also when it is disabled** |
| Data on the AWS network (**DT-Premium**) | Per GB. It depends on the Region and the edge location |
| Normal data transfer out from EC2 | The usual price, in addition |
| Public IPv4 addresses | The usual price |

DT-Premium is charged only for the **larger direction** in each hour, in or out.

**Example from AWS:** 10,000 GB in a month, of which 6,000 GB goes out. You pay DT-Premium for 6,000 GB, which is $110 in their example. With the $18 fee, the total is **$128**, plus normal data transfer.

There is no free part like CloudFront's 1 TB. After practice, **delete** the accelerator. Disabling it doesn't stop the hourly charge.

## 8. Accelerated Site-to-Site VPN

A normal VPN from your office goes over the public internet to the AWS Region. An **accelerated VPN** enters AWS at an edge location near the office. It uses Global Accelerator inside.

- It works only with a **transit gateway**. A **virtual private gateway** isn't supported.
- You can't turn it on for an existing VPN. Create a **new** connection, move to it, and delete the old one.
- **NAT traversal (NAT-T)** must be on in your office device.

## 9. Production example

A company has a live cricket score app and a game, with users in India and Europe.

| Need | Service | Why |
|---|---|---|
| Team photos and the website | CloudFront with S3 | The same files for everyone, so caching helps |
| Live game over UDP | Global Accelerator with NLBs in Mumbai and Ireland | CloudFront doesn't carry a UDP game |
| Mumbai has a problem | Global Accelerator health checks | New players go to Ireland, with the same IPs |
| Test a new Region | Traffic dial at 10% | Only a small part of the traffic goes there |
| Photographers upload large videos | S3 Transfer Acceleration | Faster uploads from far away |
| Office access to private servers | Accelerated Site-to-Site VPN | A more stable connection |

## 10. Common problems

| Problem | What to check |
|---|---|
| CLI says it can't find the endpoint or the accelerator | Add `--region us-west-2` |
| Endpoint is **unhealthy** | Is the app running? Does the security group allow the health check? |
| No traffic goes to one Region | Is its traffic dial at 0? Is the endpoint weight 0? |
| Users still reach the old endpoint after a failure | Old connections stay until they time out. Reconnect in the app |
| Long, quiet TCP connections close | The idle timeout is 340 seconds and can't be changed. TCP keep-alive packets don't help, so send real data |
| Bill continues after practice | Delete the accelerator. Disabling isn't enough |
| It isn't faster | Is the user already near the Region? Is the app itself slow? |
| Can't turn on acceleration for a VPN | Create a new connection, with a transit gateway |

## 11. Quick revision

- **Edge location** = the entrance to the AWS network near the user.
- **Backbone** = the private AWS network between edge locations and Regions.
- Four services: **CloudFront**, **Global Accelerator**, **S3 Transfer Acceleration**, **Accelerated VPN**.
- **CloudFront** = caches, HTTP. **Global Accelerator** = no cache, TCP and UDP, two fixed IPs.
- **Anycast** = the same IP from many places.
- **Listener** = port. **Endpoint group** = Region. **Endpoint** = ALB, NLB, EC2 or Elastic IP.
- **Traffic dial** = percentage for a Region. **Weight** = share for an endpoint.
- Accelerated VPN = **transit gateway** only.
- Global Accelerator costs money every hour, even when it is disabled.

## References

- Global Accelerator: [how it works](https://docs.aws.amazon.com/global-accelerator/latest/dg/introduction-how-it-works.html), [components](https://docs.aws.amazon.com/global-accelerator/latest/dg/introduction-components.html), [FAQs](https://aws.amazon.com/global-accelerator/faqs/) and [pricing](https://aws.amazon.com/global-accelerator/pricing/)
- [CloudFront and Global Accelerator compared](https://aws.amazon.com/compare/cloudfront-and-global-accelerator/)
- [Accelerated Site-to-Site VPN](https://docs.aws.amazon.com/vpn/latest/s2svpn/accelerated-vpn.html)
- [CloudFront Anycast static IPs](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/request-static-ips.html)
