# Amazon Route 53: What It Does and Why It Is Used

Amazon Route 53 is the AWS **DNS service**. It turns a name like `www.awswithsandeep.com` into the address of your application, and it can stop sending users to a server that is down.

The 53 in the name matches port 53, which DNS uses.

Related notes: [dns-basics.md](dns-basics.md), [route-53-routing-policies.md](route-53-routing-policies.md)

## Contents

- [1. What Route 53 does](#1-what-route-53-does)
- [2. Why it is used](#2-why-it-is-used)
- [3. How it works](#3-how-it-works)
- [4. Main parts](#4-main-parts)
- [5. Public and private hosted zones](#5-public-and-private-hosted-zones)
- [6. Production example: an online shop](#6-production-example-an-online-shop)
- [7. What Route 53 does not do](#7-what-route-53-does-not-do)
- [8. Cost](#8-cost)
- [9. Quick revision](#9-quick-revision)
- [References](#references)

## 1. What Route 53 does

It has three main jobs. You can use one, two or all of them.

| Job | Simple meaning | Example |
|---|---|---|
| **Domain registration** | Buy a domain name | Buy `awswithsandeep.com` |
| **DNS routing** | Tell browsers where your app is | `www` points to your load balancer |
| **Health checking** | Test that your app is working | Mumbai is down, so send users to Singapore |

## 2. Why it is used

| Problem | How Route 53 helps |
|---|---|
| Users can't remember an IP address | Gives your app a name |
| A load balancer's IPs can change | An **alias record** follows the load balancer, so you never update IPs |
| A server or a whole Region fails | **Health checks** and **failover** send users to a healthy one |
| Users are in many countries | **Latency** routing sends each user to the fastest Region |
| A new release may have bugs | **Weighted** routing sends only 5% or 10% of users to it |
| Internal apps need names too | A **private hosted zone** works only inside your VPCs |
| DNS itself must not go down | It is highly available, and AWS gives service credits if a standard hosted zone's monthly uptime is below 100% |

It also works with other AWS tools: IAM controls who can change records, and Terraform or CloudFormation can create them.

## 3. How it works

```text
1. User types www.awswithsandeep.com
2. The user's DNS server asks Route 53
3. Route 53 checks the record, routing policy and health checks
4. Route 53 replies with an address
5. The browser connects directly to that address
```

Route 53 is like a receptionist. It tells you which room to go to, but doesn't walk there with you.

## 4. Main parts

| Part | Meaning |
|---|---|
| **Hosted zone** | The container for all records of one domain |
| **Record** | One entry, such as `www` points to 192.0.2.10 |
| **Alias record** | A special record that points to an AWS resource, such as a load balancer, CloudFront or an S3 website. It works on the main domain, where a CNAME doesn't |
| **Name servers** | The four servers Route 53 gives to your public hosted zone. Your registrar must list them |
| **TTL** | How long others may keep the answer in their cache |
| **Routing policy** | The rule for choosing an answer |
| **Health check** | A repeated test of your endpoint |
| **VPC Resolver** | Answers DNS questions from inside your VPC. Its endpoints connect DNS between AWS and your office network |

## 5. Public and private hosted zones

| | Public | Private |
|---|---|---|
| Who can use it | Anyone on the internet | Only the VPCs you connect to it |
| Example | `www.awswithsandeep.com` | `db.internal.awswithsandeep.com` |
| Used for | Websites and public APIs | Databases, internal APIs, admin tools |

**Production tip:** give your database a private name and use it in the app's settings. If you move the database, you change one DNS record instead of every app.

## 6. Production example: an online shop

| Need | Route 53 setup |
|---|---|
| Customers open `awswithsandeep.com` | Alias record to CloudFront |
| The app calls `api.awswithsandeep.com` | Alias records to load balancers in Mumbai and Singapore |
| Survive a Region failure | Failover policy with health checks |
| Test a new checkout | Weighted policy, 95 and 5 |
| The app reaches its database | Record in a private hosted zone |
| Company email works | MX record |

If Mumbai goes down, the health checks fail, Route 53 starts giving out Singapore, and customers move over within a few minutes. Nobody has to change DNS by hand.

## 7. What Route 53 does not do

| It is not | Use instead |
|---|---|
| A load balancer. It doesn't see each request | Elastic Load Balancing |
| A CDN. It doesn't store your files near users | CloudFront |
| Web hosting. It only points to your site | S3, EC2, EKS |
| A web firewall | AWS WAF |

Your domain can be bought elsewhere, such as GoDaddy, and still use Route 53 for DNS.

## 8. Cost

> Checked in December 2026. Prices change, so see the [pricing page](https://aws.amazon.com/route53/pricing/) before planning costs.

| Item | Price |
|---|---|
| Hosted zone | $0.50 per month each, for the first 25 |
| Standard queries | $0.40 per million |
| Latency, geo and IP-based queries | More than standard |
| Alias queries to AWS resources such as load balancers, CloudFront and S3 websites | Free |
| Basic health check | First 50 on AWS endpoints free, then $0.50 per month. $0.75 for endpoints outside AWS |
| Domain name | Yearly fee that depends on the ending, such as `.com` |

**Example:** one hosted zone with 10 million standard queries costs $0.50 + (10 x $0.40) = **$4.50 per month**.

A hosted zone deleted within 12 hours of creation isn't charged, which is useful for practice.

## 9. Quick revision

- Route 53 is the AWS **DNS service**.
- Three jobs: **register domains, route users, check health**.
- Used for easy names, failover, speed, safe releases and private names.
- **Hosted zone** holds the records, and an **alias** points to AWS resources.
- **Public** zone is for the internet, and **private** zone is for your VPCs.
- It gives the address only. The traffic doesn't pass through it.

## References

- [What is Amazon Route 53?](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/Welcome.html)
- [Route 53 concepts](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/route-53-concepts.html)
- [VPC Resolver](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver.html)
- [Route 53 SLA](https://aws.amazon.com/route53/sla/)
