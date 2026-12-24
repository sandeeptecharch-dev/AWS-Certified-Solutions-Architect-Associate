# Route 53 Routing Policies

Route 53 is the AWS DNS service. A **routing policy** decides which answer Route 53 gives when a name has more than one possible address. Route 53 only gives the address. The traffic itself doesn't pass through it.

Related notes: [dns-basics.md](dns-basics.md)

## Contents

- [1. All policies in one table](#1-all-policies-in-one-table)
- [2. Health checks first](#2-health-checks-first)
- [3. Simple](#3-simple)
- [4. Failover](#4-failover)
- [5. Weighted](#5-weighted)
- [6. Latency](#6-latency)
- [7. Geolocation](#7-geolocation)
- [8. Geoproximity](#8-geoproximity)
- [9. IP-based](#9-ip-based)
- [10. Multivalue answer](#10-multivalue-answer)
- [11. How to choose](#11-how-to-choose)
- [12. Production example: a shopping website](#12-production-example-a-shopping-website)
- [13. Common mistakes](#13-common-mistakes)
- [14. Quick revision](#14-quick-revision)
- [References](#references)

## 1. All policies in one table

| Policy | How it chooses | Production example |
|---|---|---|
| **Simple** | One record, no health check | Small company website on one server |
| **Failover** | Primary, or secondary if the primary is unhealthy | Mumbai fails, Singapore takes over |
| **Weighted** | By the share you set | 90% to the old version, 10% to the new one |
| **Latency** | The AWS Region with the lowest latency for the user | Global app in Mumbai, Ireland and Virginia |
| **Geolocation** | Where the user is | Users in India see the Indian site |
| **Geoproximity** | Distance between user and resource, adjusted by a **bias** | Move more users to a bigger Region |
| **IP-based** | The user's IP range | Send one ISP's users to a chosen endpoint |
| **Multivalue answer** | Up to 8 healthy records, picked at random | Several web servers without a load balancer |

All of these work in a private hosted zone, except **IP-based**.

> AWS also has a ninth policy, **AZ-affinity**, which isn't in the course list. It answers with a resource in the same Availability Zone as the query, to cut latency and cross-AZ cost.

## 2. Health checks first

A health check tests your endpoint again and again. Route 53 stops giving out records whose check is failing.

| Setting | Value |
|---|---|
| How often | Every 30 seconds, or every 10 seconds (fast) |
| Failure threshold | How many checks in a row must fail. A common value is 3 |
| Healthy HTTP answer | Status 2xx or 3xx |
| Record TTL | Use 60 seconds or less with health checks |

- For **alias** records, such as one pointing to a load balancer, set **Evaluate target health** to Yes.
- A record with no health check is always treated as healthy.
- If **every** record is unhealthy, Route 53 treats them all as healthy, because it must answer something.

## 3. Simple

One name, one record.

```text
www.awswithsandeep.com  -->  192.0.2.10
```

- One record can hold several IPs. Route 53 returns all of them in random order, and the client picks one.
- The IPs are **not** health checked, so users can be sent to a dead server.
- A simple alias record can point to only one resource.

**Use it for:** a small website, or a name that points to one load balancer.

## 4. Failover

One primary and one secondary. This is **active-passive**.

```text
Primary healthy    -->  Mumbai load balancer
Primary unhealthy  -->  Singapore load balancer, or an S3 "sorry" page
```

| Primary | Secondary | Route 53 returns |
|---|---|---|
| Healthy | Any | Primary |
| Unhealthy | Healthy | Secondary |
| Unhealthy | Unhealthy | Primary |

A health check on the secondary is optional. Without one, Route 53 uses the secondary whenever the primary is down, even if the secondary is down too.

**It isn't instant.** With a check every 30 seconds, 3 failures and a TTL of 60 seconds, expect roughly 2 to 3 minutes. Some clients cache for longer.

**Use it for:** disaster recovery between Regions.

## 5. Weighted

You give each record a weight from **0 to 255**.

```text
Share = weight of this record / total of all weights
```

| Record | Weight | Share |
|---|---|---|
| Old version | 90 | 90% |
| New version | 10 | 10% |

- Weights don't need to add up to 100. Weights 3 and 1 give 75% and 25%.
- Weight **0** stops traffic to that record, unless all the other records are unhealthy.
- The split is of DNS answers, not of requests, so real traffic is only close to it.

The 10% record for the new version, as a file for `aws route53 change-resource-record-sets`:

```json
{
  "Changes": [
    {
      "Action": "UPSERT",
      "ResourceRecordSet": {
        "Name": "www.awswithsandeep.com",
        "Type": "A",
        "SetIdentifier": "new-version",
        "Weight": 10,
        "TTL": 60,
        "ResourceRecords": [{ "Value": "192.0.2.50" }]
      }
    }
  ]
}
```

Each record in the group has the same name, type and TTL, but its own `SetIdentifier`.

**Use it for:** canary and blue/green releases.

## 6. Latency

Route 53 answers with the AWS Region that has the lowest latency for the user.

```text
User in Delhi   -->  Mumbai
User in London  -->  Ireland
```

- Lowest latency isn't always the shortest distance. It depends on the network.
- Latency changes over time, so the same user can be sent to a different Region later.
- You create one latency record per Region.

**Use it for:** a global app where speed matters most.

## 7. Geolocation

You choose the answer by the user's location: continent, country, or US state.

```text
India          -->  Indian site
Europe         -->  EU site
Default (*)    -->  Global site
```

- The **smallest** area wins. A record for India beats a record for Asia.
- **Always add a default record.** Without it, users whose location is unknown or not covered get no answer.
- It is not a security control. People can use a VPN.

**Use it for:** language, local prices, and content licensed only for some countries.

## 8. Geoproximity

Route 53 looks at the distance between the user and your resources. A **bias** makes an area bigger or smaller.

| Bias | Effect |
|---|---|
| 1 to 99 | The area grows, so more users come here |
| 0 | Distance only |
| -1 to -99 | The area shrinks, so fewer users come here |

```text
Biased distance = actual distance x (1 - bias/100)
```

Example: a user is 1,000 km from Mumbai and 800 km from another location. With a bias of 50, Mumbai counts as 500 km away, so it wins.

You don't need Traffic Flow for this policy. Only the map view needs it.

**Use it for:** slowly moving users from a full Region to a bigger one.

## 9. IP-based

You already know your users' IP ranges, so you decide where each range goes.

| Term | Meaning | Example |
|---|---|---|
| CIDR block | An IP range | `203.0.113.0/24` |
| CIDR location | A named list of blocks | `isp-delhi` |
| CIDR collection | A group of locations | `my-isps` |

- Blocks can be as small as **/24** for IPv4 and **/48** for IPv6.
- The default location `*` catches everyone else.
- It doesn't work in private hosted zones.

**Use it for:** sending one ISP's users over a cheaper or faster path.

## 10. Multivalue answer

Like simple with several IPs, but each IP is its own record and can have a health check.

```text
www  -->  192.0.2.11  healthy    returned
www  -->  192.0.2.12  unhealthy  left out
www  -->  192.0.2.13  healthy    returned
```

- Route 53 returns up to **8** healthy records.
- If all are unhealthy, it returns up to 8 unhealthy ones.
- You can't create multivalue alias records.
- It is **not** a replacement for a load balancer.

**Use it for:** a few web servers with public IPs.

## 11. How to choose

| You want | Use |
|---|---|
| Just one resource | Simple |
| A standby site | Failover |
| To test a new version on a few users | Weighted |
| The fastest Region | Latency |
| Different content by country | Geolocation |
| The nearest location, with control over the area | Geoproximity |
| Control by known IP ranges | IP-based |
| Several healthy IPs in one answer | Multivalue answer |

### Easy to mix up

| Pair | Difference |
|---|---|
| Latency and geolocation | Latency is about the **fastest** Region. Geolocation is about **where the user is**, even if it is slower |
| Geolocation and geoproximity | Geolocation uses **borders**. Geoproximity uses **distance**, plus bias |
| Geolocation and IP-based | AWS works out the location. With IP-based, **you** supply the ranges |
| Simple with several IPs and multivalue | Only multivalue has **health checks** |

## 12. Production example: a shopping website

`shop.awswithsandeep.com` runs in Mumbai and Ireland.

| Need | Setup |
|---|---|
| Fast for everyone | **Latency** records for Mumbai and Ireland |
| Survive a Region failure | Alias records to each load balancer, with **Evaluate target health** on. If Mumbai is down, users get Ireland |
| Test a new checkout page | **Weighted** records on `checkout.awswithsandeep.com`, 95 and 5 |
| Internal admin tool | **Simple** record in a private hosted zone |

All records with the same name and type must use the same policy. To combine policies, point an alias record at another group of records, for example latency first and then weighted inside each Region.

> The data must be ready too. DNS can send users to Ireland, but orders will fail if the database wasn't copied there.

## 13. Common mistakes

| Mistake | Result |
|---|---|
| High TTL with failover | Users stay on the dead server until the cache ends |
| Geolocation without a default record | Some users get no answer |
| Expecting simple routing to skip a dead server | It has no health checks |
| Health check blocked by a firewall or security group | A good server is marked unhealthy |
| Using multivalue as a load balancer | No balancing by load |
| Testing weighted routing from one laptop | The cached answer repeats, so you keep seeing one version |

## 14. Quick revision

- **Simple:** one record.
- **Failover:** primary and standby.
- **Weighted:** percentage split.
- **Latency:** fastest Region.
- **Geolocation:** user's country. Add a default.
- **Geoproximity:** distance plus bias.
- **IP-based:** your own IP ranges. Not for private zones.
- **Multivalue:** up to 8 healthy IPs.
- With health checks, keep the TTL at **60 seconds or less**.

## References

- [Choosing a routing policy](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/routing-policy.html), with a page for each policy
- [How Route 53 chooses records with health checks](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/health-checks-how-route-53-chooses-records.html)
- [How Route 53 decides an endpoint is healthy](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/dns-failover-determining-health-of-endpoints.html)
- [AZ-affinity routing](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/routing-policy-azaffinity.html)
