# AWS DevOps Mastery: build "ShopFast" on AWS

**Level:** Beginner → Advanced · **Prerequisites:** a laptop, a browser, curiosity · **Estimated cost:** mostly free tier; every paid step is marked 💰 · **Format:** Git-ready Markdown notes

> One running example, all course long: **ShopFast**, an e-commerce platform on AWS serving 10 million users across multiple Regions.
> Every service you learn answers one question: *where does this sit in ShopFast, and what breaks if I get it wrong?*

## 🎯 Learning outcomes

- Design secure, highly available, cost-efficient AWS architectures (AWS Well-Architected Framework).
- Build them three ways: AWS Console, AWS CLI and Terraform.
- Run them like a DevOps team: CI/CD, monitoring, security and cost control.
- Prepare for **AWS Solutions Architect Associate (SAA-C03)** and **DevOps Engineer Professional (DOP-C02)**.

## 🏪 Meet ShopFast

```mermaid
flowchart LR
  U[10M users] --> R53[Route 53 DNS] --> CF[CloudFront CDN]
  CF --> S3[(S3: website)]
  CF --> WAF[WAF] --> ALB[Application Load Balancer]
  ALB --> ECS[ECS / EKS containers]
  ECS --> AUR[(Aurora: orders)]
  ECS --> DDB[(DynamoDB: carts)]
  ECS --> EC[(ElastiCache: cache)]
  ECS --> SQS[SQS / SNS / EventBridge] --> L[Lambda: emails, invoices]
```

| Layer | AWS services |
|---|---|
| Frontend | S3 + CloudFront |
| API | ALB → ECS/EKS containers, some Lambda |
| Data | RDS/Aurora (orders), DynamoDB (cart, sessions), ElastiCache (cache) |
| Async | SQS, SNS, EventBridge (order events, emails) |
| Security | IAM, KMS, Secrets Manager, WAF, Shield, GuardDuty |
| Delivery | CodePipeline / GitHub Actions → ECR → ECS/EKS; Terraform / CloudFormation |
| Observability | CloudWatch, X-Ray, CloudTrail |

## 🗺️ Learning roadmap

| # | Module | What ShopFast gets | Status |
|---|---|---|---|
| 00 | `00-aws-fundamentals/` | Regions, AZs, account, billing alarms, CLI | planned |
| 01 | `01-iam-security/` | Who can do what | planned |
| 02 | [`02-vpc-networking/`](02-vpc-networking/README.md) | The private network everything lives in | **in progress** |
| 03 | `03-compute-ec2/` | Servers, load balancers, Auto Scaling | planned |
| 04 | `04-storage-s3/` | Website files, invoices, CloudFront | planned |
| 05 | `05-databases/` | Orders, carts, cache | planned |
| 06 | `06-containers/` | ECR, ECS Fargate, EKS | planned |
| 07 | `07-serverless/` | Lambda, API Gateway, queues, events | planned |
| 08 | `08-iac/` | CloudFormation, Terraform, CDK | planned |
| 09 | `09-ci-cd/` | Pipelines, GitHub Actions + OIDC | planned |
| 10 | `10-monitoring-logging/` | CloudWatch, X-Ray, CloudTrail, Config | planned |
| 11 | `11-security-compliance/` | KMS, secrets, WAF, GuardDuty | planned |
| 12 | `12-cost-optimization/` | Savings Plans, Spot, Budgets | planned |
| ★ | `projects/shopfast-on-aws/` | Capstone: all of it with Terraform + CI/CD | planned |

## 📁 How each lesson is organised

```
<module>/<NN-topic>/      # e.g. 02-vpc-networking/01-vpc-cidr/
├── notes.md           # the lesson (11 parts, always the same order)
├── labs.md            # 3 exercises, Easy → Medium → Real-world, with 🧹 cleanup
├── solutions.md       # lab solutions with explanations
├── cheatsheet.md      # quick revision
├── linkedin-post.md   # post text + character count
├── linkedin-image.svg # 1200×1200 infographic (open in a browser, export PNG)
├── image-prompt.md    # text-to-image prompt (alternative artistic image)
└── code/
    ├── terraform/     # production-style Terraform
    └── cli/           # AWS CLI scripts (+ small Python helpers)
```

Lesson format: 🎯 Why → 🧠 Analogy → 🔍 Concept → 🗺️ Diagram → ⚖️ When to use → 💻 Hands-on → 🏭 Production → ⚠️ Mistakes → 🧪 Labs → 🎤 Interview → 📝 Cheat sheet.

## 🧰 Prerequisites

- An AWS account with **MFA on root** and a billing alarm.
- AWS CLI v2, signed in with `aws configure sso` (never long-lived access keys).
- Terraform ≥ 1.10 (for S3 native state locking).
- Default Region in all examples: **`ap-south-1` (Mumbai)**.

## 💰 Cost warning

Most labs fit the AWS Free Tier. Some do not: **NAT gateways, public IPv4 addresses, interface endpoints, load balancers and databases bill by the hour.**
Every lab ends with a 🧹 **Cleanup** section. Run it the same day. Set an AWS Budget of $5 before you start.

## 🔐 Golden rules

- Never commit access keys. Use IAM roles, SSO, or placeholders like `<YOUR_ACCOUNT_ID>`.
- Tag every resource: `Project`, `Environment`, `Owner`, `CostCenter`.
- Terraform state lives in a remote, encrypted S3 bucket, never on your laptop.
