# 2.8 VPC Endpoints & PrivateLink: Cheat sheet

| | |
|---|---|
| **Level** | Beginner → Advanced (revision) |
| **Prerequisites** | [notes.md](notes.md) |
| **Estimated cost** | Free to read 🙂 (interface endpoints themselves: 💰 see below) |

**🎓 Outcome:** revise VPC endpoints in 3 minutes before an interview or exam.

---

## 🧠 One-line analogy

**Gateway endpoint** = a private covered walkway from your society to two big stores (S3, DynamoDB), shown by a signboard (route). **Interface endpoint** = a branch counter of the shop opened **inside** your building, with its own flat number (private IP).

> 💡 **Interview tip:** Gateway endpoint = **S3 and DynamoDB**. Interface endpoint = **PrivateLink and ENI**.

## ⚖️ Gateway vs Interface

| | Gateway | Interface |
|---|---|---|
| Services | S3, DynamoDB only | 100+ AWS services + partner/your own services |
| Mechanism | Route: `pl-… → vpce-…` in route tables | ENI with a private IP in each chosen subnet |
| Powered by | Routing | AWS PrivateLink |
| You choose | Route tables | Subnets (1 per AZ) + security group |
| DNS | No change | Private DNS: public name → private IP |
| Security group | ❌ | ✅ inbound 443 from apps |
| Endpoint policy | ✅ | ✅ (most services) |
| From on-prem / peered VPC / TGW | ❌ | ✅ |
| Cross-Region | ❌ same Region only | Endpoint services: yes (extra fee) |
| Cost | **Free** | 💰 per hour per AZ + per GB |
| Metrics | None (use Flow Logs) | `AWS/PrivateLinkEndpoints` |

## 📌 Must-remember facts

- Endpoints reach **one service**, never the internet.
- Gateway route wins over `0.0.0.0/0 → nat` by **longest prefix match**.
- Attach the gateway endpoint to **every** private route table.
- Interface endpoint private DNS needs VPC `enableDnsSupport` + `enableDnsHostnames`.
- PrivateLink = **one-way** (consumer → provider) and works with **overlapping CIDRs**.
- Provider side of PrivateLink = **NLB (or GWLB) + endpoint service**; consumer side = interface endpoint.
- S3 and DynamoDB **also** have interface endpoints (for on-prem/other VPCs). Inside the VPC, gateway is the free default.
- Bucket lock-down: `aws:SourceVpce` (or `aws:SourceVpc`). `aws:SourceIp` does **not** work through endpoints.
- Bandwidth: interface endpoint 10 Gbps per AZ, auto-scales to 100 Gbps.
- Other types: **Gateway Load Balancer endpoint** (firewall appliances), **Resource** and **Service-network** endpoints (VPC Lattice).

## 🧰 "What endpoints do I need?" recipes

| Workload in a no-NAT subnet | Endpoints |
|---|---|
| SSM Session Manager / Run Command | `ssm`, `ssmmessages`, `ec2messages` |
| ECS/EKS pulling from ECR | `ecr.api`, `ecr.dkr`, **S3 gateway**, `logs` (+ `sts` for IRSA) |
| App reading secrets | `secretsmanager`, `kms` |
| Metrics and logs | `monitoring`, `logs` |
| Lambda in a VPC calling DynamoDB | **DynamoDB gateway** |

## 💻 CLI

```bash
aws ec2 describe-vpc-endpoint-services --filters Name=service-type,Values=Gateway --query 'ServiceDetails[].ServiceName'
aws ec2 create-vpc-endpoint --vpc-id <VPC_ID> --vpc-endpoint-type Gateway \
  --service-name com.amazonaws.ap-south-1.s3 --route-table-ids <RT_ID_1> <RT_ID_2>
aws ec2 create-vpc-endpoint --vpc-id <VPC_ID> --vpc-endpoint-type Interface \
  --service-name com.amazonaws.ap-south-1.ssm --subnet-ids <SUBNET_A> <SUBNET_B> \
  --security-group-ids <SG_ID> --private-dns-enabled
aws ec2 describe-vpc-endpoints --filters Name=vpc-id,Values=<VPC_ID>
aws ec2 modify-vpc-endpoint --vpc-endpoint-id <VPCE_ID> --policy-document file://policy.json
aws ec2 describe-prefix-lists --filters Name=prefix-list-name,Values=com.amazonaws.ap-south-1.s3
aws ec2 delete-vpc-endpoints --vpc-endpoint-ids <VPCE_ID>
```

## 💰 Pricing (ap-south-1, approx.; confirm on the PrivateLink pricing page)

| Item | Price | Per month |
|---|---|---|
| Gateway endpoint (S3, DynamoDB) | **free** | $0 |
| Interface endpoint | ~$0.013/hour **per AZ** | ~$9.50 per AZ, ~$28.50 for 3 AZs |
| Interface endpoint data | ~$0.01/GB (first 1 PB) | 1 TB ≈ $10 |
| NAT data (for comparison) | ~$0.056/GB | 1 TB ≈ $57 |
| Break-even (3 AZs) | ~620 GB/month per endpoint | above it, interface beats NAT |

## 👀 Alarms

`AWS/PrivateLinkEndpoints`: `PacketsDropped > 0` (SG/NACL problem) · `BytesProcessed` (cost trend) · CloudTrail alert on `DeleteVpcEndpoints` / `ModifyVpcEndpoint`.

## ✅ Best practices

- S3 + DynamoDB **gateway endpoints in every VPC**, on every private route table. Free.
- Endpoint policies: allow only your buckets/tables **plus** the AWS-owned buckets ECR and SSM need.
- Bucket policies: deny object access unless `aws:SourceVpce` matches (deny data actions, not bucket admin).
- Interface endpoints in **every AZ** in prod; 1 AZ in dev.
- Endpoint SG: 443 from app subnets only.
- Many VPCs: centralise interface endpoints in a shared-services VPC.
- Lab cleanup order: **delete endpoints → wait → terminate EC2 → delete bucket → delete VPC**.
