# 1. Getting Started with AWS

> **City analogy:** AWS is a city you build. Regions are cities, Availability Zones are separate neighbourhoods inside each city, and Edge Locations are small kiosks close to where people live.

## Part 1: AWS Global Infrastructure

Topics in this part:
- Regions and Availability Zones
- Local Zones
- Wavelength Zones
- Edge Locations
- Outposts

**Current size:** 39 Regions and 124 Availability Zones, with 2 more Regions (Saudi Arabia, Chile) and 7 more AZs announced. These numbers keep growing, so check the AWS Global Infrastructure page before class.

---

### Why do we need data centres at all?

To run any application you need three things:

| You need | Example |
|---|---|
| **Compute** | Servers that run your code |
| **Storage** | Files and databases |
| **Network** | So users can reach your app |

All three come from hardware sitting in data centres. Instead of building your own data centre, you rent AWS's. AWS groups its data centres into **Regions**.

> **Analogy:** Opening a shop needs a building, a storeroom and a road to your door. AWS already built the buildings, storerooms and roads in many cities. You just pick a city and move in.

---

### Regions

A **Region** is a physical location in the world (a city or area) where AWS clusters its data centres.

- Every Region has a **code**. Example: North Virginia = `us-east-1`, Mumbai = `ap-south-1`.
- In the AWS Console you choose which Region you are working in (top-right menu).
- Each Region has **at least 3 AZs**. Other clouds often call a single data centre a "region"; AWS does not.
- Regions are isolated from each other. Most AWS services are **Region-scoped**.

> **Analogy:** A Region is a **city**. Mumbai, Virginia, Frankfurt are all cities where AWS has built its campus.

#### Why so many Regions? 5 reasons to choose a Region

| # | Reason | Simple example |
|---|---|---|
| 1 | **Latency** | Users are in India, so host in Mumbai, not Virginia. Shorter distance, faster app. |
| 2 | **Data residency and compliance** | The law says data must stay inside the country, so pick a Region in that country. |
| 3 | **Disaster recovery** | Run in one Region, keep backups in another Region. |
| 4 | **Pricing** | Prices differ by Region (e.g. EC2 costs $1 in one, $0.90 in another). Test/dev can go to the cheaper Region. |
| 5 | **Service and hardware availability** | New services and special hardware (e.g. GPU instances for HPC) are not in every Region. Check before you choose. |

> **Memory hook: "LDDPS"** → **L**atency, **D**ata residency, **D**isaster recovery, **P**rice, **S**ervice availability.
>
> **Analogy:** Choosing a city to open a shop: near your customers (latency), allowed by local law (compliance), a second city for a backup branch (DR), cheaper rent (pricing), and does the city even sell what you need (availability).

---

### Availability Zones (AZs)

An **Availability Zone** is one or more separate data centres inside a Region, each with:

- Its own **redundant power, cooling and physical security**
- Location on **different floodplains**, many kilometres apart, but **all within ~100 km (60 miles)** of each other
- **High-bandwidth, ultra-low-latency, fully redundant** private fibre links to the other AZs
- **All traffic between AZs encrypted**

When you launch an EC2 instance, it lives in **one** AZ.

> **Analogy:** If a Region is a city, AZs are **separate neighbourhoods** with their own power station and water supply. A flood or power cut in one neighbourhood does not black out the others, but they are close enough that a phone call between them is instant.

#### Why 100 km? (Synchronous replication)
Picture a primary database in AZ-A and a copy in AZ-B. Every write must reach both copies **at the same moment** (synchronous replication). If AZs were too far apart, each write would take longer and "real-time" would break. Up to ~100 km keeps it fast enough while still far enough apart to survive local disasters.

> **Analogy:** Two friends writing the same diary. If they sit in nearby houses, they can call and write each line together. If one moves to another country, the calls lag and their diaries drift apart.

#### Why 3 or more AZs? 3 big benefits

| Benefit | What it means | Example |
|---|---|---|
| **High availability and failover** | If one AZ fails, the app keeps running in another | Primary DB in AZ-A, standby in AZ-B |
| **Durability of data** | AWS keeps copies of your data across AZs | S3 stores copies in multiple AZs automatically, giving **11 nines (99.999999999%) durability** |
| **Scaling and capacity** | Spread instances across AZs; if one AZ runs out of an instance type, launch in another | Horizontal scaling across AZ-A, B, C |

> **Analogy:** Do not keep all your money in one bank branch. Spread it across three branches in the city. One branch floods, your money is still safe and you can still withdraw.

#### How many AZs per Region?
It varies. Example from the lecture: **Mumbai has 3 AZs, North Virginia has 6.**

#### AZ Name vs AZ ID (a favourite trick topic)

| | Example | Same for everyone? |
|---|---|---|
| **AZ Name** | `ap-south-1a`, `ap-south-1b`, `ap-south-1c` | **No.** Mapped differently per account |
| **AZ ID** | `aps1-az1`, `aps1-az2`, `aps1-az3` | **Yes.** Points to the same physical AZ for everyone |

So `ap-south-1a` in your account might be `aps1-az1`, while in your friend's account `ap-south-1a` might be `aps1-az3`.

**Why does AWS shuffle names?** People naturally pick the first option, "1a". If names were fixed, everyone would crowd one physical AZ and the others would sit idle. Shuffling spreads customers evenly.

> **Analogy:** A cinema with 3 identical halls. If every ticket said "Hall 1" first, everyone would queue for Hall 1. So the cinema gives each customer a different "Hall 1". To meet a friend in the **same** hall, compare the real hall number (AZ ID), not the label on your ticket (AZ Name).

> **Why it matters later:** Use **AZ IDs** when coordinating resources across accounts (for example shared subnets or cross-account placement). This comes back in EC2 pricing and AZ data-transfer charges.

---

### Beyond Regions: other places AWS runs

#### Local Zones
- Mini-AZs placed **in specific big cities**, closer to users than the parent Region.
- For apps needing **single-digit millisecond latency** for users in that city (media rendering, real-time gaming, live video).
- **Cost more** than a normal Region, so the Region is always your first choice.

> **Analogy:** A **branch office in your suburb** of the main city office. Quicker to reach, but rent is higher.

#### Wavelength Zones
- AWS compute and storage placed **inside telecom providers' 5G networks**.
- Traffic from a mobile device **never leaves the mobile network** to reach your app, giving **ultra-low latency**.
- Use cases: multiplayer mobile games, AR/VR, connected cars, live streaming.
- Specialised and **more expensive**.

> **Analogy:** A **food stall inside the railway station**. Passengers (5G users) get served without ever stepping outside the station.

#### Edge Locations (Points of Presence)
- **Not** for deploying your app. They **cache content** and carry traffic over the **AWS private network**.
- Used by **Amazon CloudFront** (CDN, caching) and **AWS Global Accelerator** (fast routing over the AWS backbone). Route 53 also runs from edge locations.
- Example: a Netflix-style app hosted in one Region. Without edge, video travels many hops over the public internet. With edge, the movie is cached at the nearest edge location, and the next viewer in that area gets it from there.

> **Analogy:** **Neighbourhood kiosks** that stock the most popular items. You do not drive to the main warehouse; you grab it from the kiosk down the road.

#### AWS Outposts
- AWS **delivers a rack (or servers) to your own data centre or factory**.
- Runs AWS services like **EC2, S3 (on Outposts), EBS, RDS, ECS/EKS** locally, managed by AWS, with the same APIs and console.
- For **data that cannot leave your premises**, low-latency access to local systems, or local data processing.

> **Analogy:** AWS **sets up a franchise counter inside your own building**. Same menu and staff training, but it sits in your office.

---

## Quick comparison

| Location type | Can I deploy apps? | Where is it? | Why use it? | Cost |
|---|---|---|---|---|
| **Region / AZ** | Yes | AWS campus in a geographic area | Default choice; HA across AZs | Standard |
| **Local Zone** | Yes (selected services) | Large city near users | Single-digit ms latency for a city | Higher |
| **Wavelength Zone** | Yes (selected services) | Inside telecom 5G network | Ultra-low latency for mobile/5G | Higher |
| **Edge Location** | No (cache and routing only) | Hundreds of cities worldwide | Faster content delivery (CloudFront, Global Accelerator) | Per service |
| **Outposts** | Yes | Your own data centre | Data must stay on-prem; low latency to local systems | You pay for the rack |

## Exam tips (SAA-C03)
- **"Data must stay in country X"** → pick a Region in that country (compliance / data residency).
- **"High availability"** → deploy across **multiple AZs**. **"Disaster recovery from a regional outage"** → use **multiple Regions**.
- **Synchronous replication** (e.g. RDS Multi-AZ) works because AZs are close (within ~100 km). Cross-Region replication is usually **asynchronous**.
- **S3 Standard** stores data across **at least 3 AZs** → 11 nines durability. (S3 One Zone-IA uses one AZ only.)
- **"Single-digit ms latency for users in a specific metro city"** → **Local Zones**.
- **"5G mobile devices, ultra-low latency"** → **Wavelength**.
- **"Run AWS services on-premises / data cannot leave the facility"** → **Outposts**.
- **"Cache static content close to users"** → **CloudFront (Edge Locations)**. **"Static IPs, fast global routing, TCP/UDP"** → **Global Accelerator**.
- **AZ names differ per account**; use **AZ IDs** to identify the same physical AZ across accounts.
- Most services are **Region-scoped**. Global ones: **IAM, Route 53, CloudFront, WAF (for CloudFront)**.

## Common traps
- Edge Locations are **not** where you run EC2. They only cache and route.
- A Region has **at least 3** AZs, not exactly 3 (Virginia has 6).
- `us-east-1a` in your account is **not necessarily** the same physical AZ as `us-east-1a` in another account.
- Local Zones and Wavelength are **not** the default; they cost more. Use a Region unless the question stresses ultra-low latency for a specific city or 5G.

## Recall check
- [ ] What three things does every app need? (compute, storage, network)
- [ ] Can I list the 5 reasons for choosing a Region? (LDDPS)
- [ ] Why are AZs within ~100 km of each other?
- [ ] What are the 3 benefits of multiple AZs?
- [ ] What is the difference between AZ Name and AZ ID, and why does AWS shuffle names?
- [ ] Can I match Local Zone, Wavelength, Edge Location and Outposts to a use case?

## Coming next in this section
- AWS account structure (high level)
- Overview of AWS services from a Solutions Architect's view

## My notes
_Add your own notes here._
