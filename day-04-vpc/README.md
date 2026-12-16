# Module 02: VPC & Networking

**Level:** Beginner → Advanced · **Prerequisites:** an AWS account, AWS CLI v2 · **Estimated cost:** free, except NAT gateways and interface endpoints (💰 marked in labs)

> Every ShopFast component (load balancers, containers, databases, caches) lives inside a network you design.
> Get the network right and everything after it is easier. Get it wrong and you pay for it on Black Friday.

## 🎯 Module outcomes

- Design a 3-tier, 3-AZ VPC (Virtual Private Cloud) with a CIDR plan that will not clash later.
- Control traffic with route tables, gateways, security groups and NACLs.
- Keep traffic private and cheap with VPC endpoints and connect many VPCs.
- Route users to the healthy Region with Route 53.

## 📚 Sub-lessons

| # | Sub-lesson | Covers | ShopFast question it answers | Status |
|---|---|---|---|---|
| 2.1 | [VPC foundations](01-vpc-foundations/notes.md) | VPC, CIDR, subnets, route tables, Internet Gateway, NAT gateway | "Where do our servers and databases live, and how do they reach the internet safely?" | ✅ ready |
| 2.2 | Security groups, NACLs & Flow Logs | Stateful vs stateless firewalls, SG referencing, VPC Flow Logs | "Who is allowed to talk to the orders database?" | next |
| 2.3 | Private connectivity | Gateway & interface endpoints, PrivateLink, VPC peering, Transit Gateway, VPN / Direct Connect | "How do containers reach S3 and ECR without the NAT bill, and how do 20 VPCs talk?" | planned |
| 2.4 | Route 53 | Hosted zones, record types, routing policies, health checks, multi-Region failover | "How does shopfast.com find the healthy Region?" | planned |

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

```
02-vpc-networking/
├── README.md                 # this file
└── 01-vpc-foundations/       # 2.1
    ├── notes.md  labs.md  solutions.md  cheatsheet.md
    ├── linkedin-post.md  linkedin-image.svg  image-prompt.md
    └── code/
        ├── terraform/        # production-style 3-tier VPC module
        └── cli/              # build + cleanup scripts
```

Sub-lessons 2.2 to 2.4 get the same layout when written.
