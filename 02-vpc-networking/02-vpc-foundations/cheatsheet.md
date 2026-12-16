# 2.2 VPC Foundations: Cheat sheet

| | |
|---|---|
| **Level** | Beginner → Advanced (revision) |
| **Prerequisites** | [notes.md](notes.md) |
| **Estimated cost** | Free to read 🙂 |

**🎓 Outcome:** revise VPC basics in 5 minutes before an interview or exam.

---

## 🧠 One-line analogies

| AWS | Housing society |
|---|---|
| VPC | The gated society |
| CIDR | Its plot-number range |
| Subnet | A building (in one AZ) |
| Route table | Road signs |
| Internet Gateway | Main gate (two-way) |
| NAT gateway | Courier desk (outbound only) |

## 🔑 Must-remember rules

- **VPC = one Region. Subnet = one AZ.**
- **Public subnet = route `0.0.0.0/0 → igw-`.** Nothing else makes it public.
- **Private subnet = no IGW route.** With NAT it can call out; without NAT it is isolated.
- **Zonal NAT lives in a public subnet.** Regional NAT needs no subnet.
- **Every route table has a `local` route** for the VPC CIDR. Can't delete it.
- **5 IPs reserved per subnet:** `.0`, `.1` router, `.2` DNS, `.3` reserved, last = broadcast.
- **CIDRs can't overlap** if you ever want peering or Transit Gateway.

## 📏 CIDR quick table

| Prefix | Total IPs | Usable in AWS | Typical use |
|---|---|---|---|
| `/16` | 65,536 | n/a | Whole VPC |
| `/20` | 4,096 | 4,091 | App subnet (ECS/EKS) |
| `/24` | 256 | 251 | Public or data subnet |
| `/26` | 64 | 59 | Small tier |
| `/28` | 16 | 11 | Smallest allowed |

## 📊 Key limits (default quotas, per Region)

| Item | Default |
|---|---|
| VPCs per Region | 5 (adjustable) |
| IPv4 CIDRs per VPC | 5 (1 primary + 4 secondary) |
| Subnets per VPC | 200 |
| Route tables per VPC | 200 |
| Routes per route table | 50 (adjustable up to 1,000) |
| Internet Gateways per VPC | 1 |
| NAT gateways per AZ | 5 |
| Elastic IPs per Region | 5 |
| NAT bandwidth | Scales to 100 Gbps |

## 💻 CLI commands

```bash
aws ec2 create-vpc --cidr-block 10.0.0.0/16                      # new VPC
aws ec2 modify-vpc-attribute --vpc-id <VPC> --enable-dns-hostnames '{"Value":true}'
aws ec2 create-subnet --vpc-id <VPC> --cidr-block 10.0.0.0/24 --availability-zone ap-south-1a
aws ec2 create-internet-gateway                                   # then attach-internet-gateway
aws ec2 create-route --route-table-id <RT> --destination-cidr-block 0.0.0.0/0 --gateway-id <IGW>
aws ec2 create-nat-gateway --subnet-id <PUBLIC_SUBNET> --allocation-id <EIP_ALLOC>   # zonal 💰
aws ec2 create-nat-gateway --vpc-id <VPC> --availability-mode regional               # regional 💰
aws ec2 describe-route-tables --filters Name=association.subnet-id,Values=<SUBNET>   # "is it public?"
aws ec2 describe-subnets --query 'Subnets[].[SubnetId,AvailableIpAddressCount]'      # IPs left
```

## 💰 Pricing points (ap-south-1, check the pricing page)

| Item | Price |
|---|---|
| VPC, subnets, route tables, IGW | Free |
| NAT gateway | ~$0.056/hour + ~$0.056/GB |
| Public IPv4 (in use or idle) | $0.005/hour |
| Cross-AZ data | ~$0.01/GB each direction |
| S3 / DynamoDB gateway endpoint | Free |

## ✅ Best practices

1. Custom VPC via Terraform, never prod in the default VPC.
2. 3 AZs × 3 tiers (public / app / data).
3. `/20`+ app subnets for containers; leave spare CIDR space.
4. NAT per AZ (or regional NAT) in prod; per-AZ route tables.
5. Data subnets: local route only.
6. Free S3/DynamoDB gateway endpoints on every VPC.
7. Plan CIDRs centrally (IPAM) so nothing overlaps.
8. Lock the default SG; tag everything; alert on route changes.

## 🎯 Exam cues

| If the question says… | Think… |
|---|---|
| "instance has public IP but unreachable" | Route table missing IGW route |
| "private instances need patches from internet" | NAT gateway in public subnet |
| "NAT must survive AZ failure" | NAT per AZ, or regional NAT |
| "IPv6 outbound only" | Egress-only Internet Gateway |
| "ran out of IPs in EKS" | Secondary CIDR / bigger subnets |
| "cheapest way for private subnet to reach S3" | S3 gateway endpoint (free) |
