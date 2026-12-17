# Module 02: VPC & Networking

**Level:** Beginner → Advanced · **Prerequisites:** an AWS account, AWS CLI v2 · **Estimated cost:** free, except NAT gateways and interface endpoints (💰 marked in labs)

> Every ShopFast component (load balancers, containers, databases, caches) lives inside a network you design.
> Get the network right and everything after it is easier. Get it wrong and you pay for it on Black Friday.

## 🎯 Module outcomes

- Design a 3-tier, 3-AZ VPC (Virtual Private Cloud) with a CIDR plan that will not clash later.
- Control traffic with route tables, gateways, security groups and NACLs.
- Keep traffic private and cheap with VPC endpoints and connect many VPCs.
- Route users to the healthy Region with Route 53.

## 📚 Topics (reading order)

| # | Topic | Covers | ShopFast question it answers | Status |
|---|---|---|---|---|
| 2.1 | [VPC CIDR](01-vpc-cidr/notes.md) | Classful vs CIDR, base address + prefix, binary, 2^(32−prefix), 5 reserved IPs, RFC 1918, /16–/28, subnets across AZs, secondary CIDRs, EKS pod space, overlap, IPAM, IPv6 | "How do we number every server in dev, staging and prod without ever clashing?" | ✅ ready |
| 2.2 | [VPC foundations](02-vpc-foundations/notes.md) | Route tables, Internet Gateway, NAT gateway (zonal and regional), public vs private subnets | "How do our subnets reach the internet safely?" | ✅ ready |
| 2.3 | [Subnets](03-subnets/notes.md) | One subnet = one AZ, sizing and the 5 reserved IPs, public / app / data tiers, IPs for containers | "Why did checkout containers fail to start in the Diwali sale?" | ✅ ready |
| 2.4 | [Route tables](04-route-tables/notes.md) | Routes and targets, the `local` route, main table vs explicit association, longest prefix match, per-AZ app tables | "Why were orders stuck after we added a payments subnet?" | ✅ ready |
| 2.5 | [Internet Gateway](05-internet-gateway/notes.md) | Attach, 1:1 NAT, the 4 keys for internet access, IGW vs NAT vs egress-only IGW | "Why can't customers reach our new landing page?" | ✅ ready |
| 2.6 | [NAT Gateway](06-nat-gateway/notes.md) | Why private servers need NAT, Elastic IP, NAT in a public subnet, one NAT per AZ, regional NAT gateway (automatic vs manual), egress control, gateway endpoints to cut cost | "Why did checkout fail in all 3 AZs when one AZ had trouble?" | ✅ ready |
| 2.7 | Security groups, NACLs & Flow Logs | Stateful vs stateless firewalls, SG referencing, VPC Flow Logs | "Who is allowed to talk to the orders database?" | next |
| 2.8 | [VPC endpoints & PrivateLink](08-vpc-endpoints/notes.md) | Gateway endpoints (S3, DynamoDB, a route, free), interface endpoints (ENI + private IP, paid), AWS PrivateLink, private DNS, endpoint and bucket policies (`aws:SourceVpce`), cost vs NAT | "How do payments containers with no internet pull images, read secrets and save receipts?" | ✅ ready |
| 2.9 | VPC peering, Transit Gateway & hybrid | VPC peering, Transit Gateway, shared endpoints, VPN / Direct Connect | "How do 20 ShopFast VPCs and the warehouse talk to each other?" | planned |
| 2.10 | Route 53 | Hosted zones, record types, routing policies, health checks, multi-Region failover | "How does shopfast.com find the healthy Region?" | planned |

> 2.2 gives the big picture in one sitting. 2.3 to 2.6 are short deep dives on one building block each, with one ShopFast incident and one concrete example per lesson.

## 🗺️ The ShopFast network you will build

```mermaid
flowchart TB
  subgraph VPC["shopfast-prod VPC 10.0.0.0/16 (ap-south-1)"]
    direction TB
    subgraph PUB["Public subnets (ALB, NAT)"]
      P1[10.0.0.0/24 AZ-a]
      P2[10.0.1.0/24 AZ-b]
      P3[10.0.2.0/24 AZ-c]
    end
    subgraph APP["Private app subnets (ECS tasks)"]
      A1[10.0.16.0/20 AZ-a]
      A2[10.0.32.0/20 AZ-b]
      A3[10.0.48.0/20 AZ-c]
    end
    subgraph DATA["Private data subnets (Aurora, ElastiCache)"]
      D1[10.0.64.0/24 AZ-a]
      D2[10.0.65.0/24 AZ-b]
      D3[10.0.66.0/24 AZ-c]
    end
  end
  IGW[Internet Gateway] --- PUB
  PUB --> APP --> DATA
```

## 📁 Folder map

Every lesson folder has the same layout.

```
02-vpc-networking/
├── README.md                 # this file
├── 01-vpc-cidr/              # 2.1
│   ├── notes.md  labs.md  solutions.md  cheatsheet.md
│   ├── linkedin-post.md  linkedin-image.svg  image-prompt.md
│   └── code/
│       ├── terraform/        # cidr-plan (free, no AWS calls) + ipam
│       └── cli/              # AWS CLI scripts + Python CIDR helpers
├── 02-vpc-foundations/       # 2.2
│   ├── notes.md  labs.md  solutions.md  cheatsheet.md
│   ├── linkedin-post.md  linkedin-image.svg  image-prompt.md
│   └── code/
│       ├── terraform/        # production-style 3-tier VPC module
│       └── cli/              # build + cleanup scripts
├── 03-subnets/               # 2.3
│   ├── notes.md  labs.md  solutions.md  cheatsheet.md
│   ├── linkedin-post.md  linkedin-image.svg
│   └── code/
│       ├── terraform/        # 3 tiers x N AZs from one map
│       └── cli/              # create + cleanup, subnet_ip_usage.py
├── 04-route-tables/          # 2.4
│   ├── notes.md  labs.md  solutions.md  cheatsheet.md
│   ├── linkedin-post.md  linkedin-image.svg
│   └── code/
│       ├── terraform/        # public / per-AZ app / data tables, main table locked
│       └── cli/              # create + cleanup, route_audit.py
├── 05-internet-gateway/      # 2.5
│   ├── notes.md  labs.md  solutions.md  cheatsheet.md
│   ├── linkedin-post.md  linkedin-image.svg
│   └── code/
│       ├── terraform/        # IGW + the 4 keys, optional landing-page EC2
│       └── cli/              # create + cleanup, internet_check.py
├── 06-nat-gateway/           # 2.6
│   ├── notes.md  labs.md  solutions.md  cheatsheet.md
│   ├── linkedin-post.md  linkedin-image.svg
│   └── code/
│       ├── terraform/        # nat_mode = single | per_az | regional, gateway endpoints, alarms
│       └── cli/              # Demo VPC + add NAT + test from B + cleanup, nat_audit.py, nat_cost.py
├── (07 reserved for 2.7 Security groups, NACLs & Flow Logs)
└── 08-vpc-endpoints/         # 2.8
    ├── notes.md  labs.md  solutions.md  cheatsheet.md
    ├── linkedin-post.md  linkedin-image.svg
    └── code/
        ├── terraform/        # private-only VPC, S3/DynamoDB gateway endpoints + policies, interface endpoints, VPC-only bucket
        └── cli/              # private Demo VPC + SSM endpoints + S3 gateway + test from B + cleanup, endpoint_audit.py, endpoint_cost.py
```

`linkedin-image.png` (a ready PNG export of the SVG) also sits in each folder; it is git-ignored. Topics 2.7, 2.9 and 2.10 get the same layout. 2.8 was written before 2.7, so its folder number (08) is already reserved in the reading order. From 2.3 on, lessons no longer include `image-prompt.md`.
