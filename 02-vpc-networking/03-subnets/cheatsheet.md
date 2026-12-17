# 2.3 Subnets: Cheat sheet

| | |
|---|---|
| **Level** | Beginner → Advanced (revision) |
| **Prerequisites** | [notes.md](notes.md) |
| **Estimated cost** | Free to read 🙂 |

**🎓 Outcome:** revise subnets in 3 minutes before an interview or exam.

---

## 🧠 One-line analogy

VPC = gated society · **subnet = one building** · public subnet = shop-front building · data subnet = bank vault in the basement.

## 🔑 Must-remember rules

- **Subnet = one AZ.** Never two.
- **Usable IPs = 2^(32−prefix) − 5.** Smallest subnet `/28` (11 usable). Largest `/16`.
- **Reserved:** network (.0), router (.1), DNS (.2), future (.3), broadcast (last).
- **Public/private is decided by the route table,** not by the subnet.
- **Subnet CIDRs can't change.** Add new subnets instead.
- **Containers need IPs:** Fargate task / EKS pod = 1 IP each → app subnets `/20`.

## 📏 Sizes

| Prefix | Total | Usable | ShopFast use |
|---|---|---|---|
| `/20` | 4,096 | 4,091 | App tier (ECS tasks) |
| `/24` | 256 | 251 | Public (ALB, NAT), data (Aurora) |
| `/26` | 64 | 59 | Small tools |
| `/27` | 32 | 27 | Minimum for an ALB |
| `/28` | 16 | 11 | Smallest allowed |

## 💻 CLI

```bash
aws ec2 create-subnet --vpc-id <VPC_ID> --cidr-block 10.0.16.0/20 --availability-zone ap-south-1a
aws ec2 describe-subnets --filters Name=vpc-id,Values=<VPC_ID> --query 'Subnets[].[SubnetId,AvailabilityZone,CidrBlock,AvailableIpAddressCount]' --output table
aws ec2 modify-subnet-attribute --subnet-id <SUBNET_ID> --no-map-public-ip-on-launch
aws ec2 describe-availability-zones --query 'AvailabilityZones[].[ZoneName,ZoneId]' --output table
aws ec2 delete-subnet --subnet-id <SUBNET_ID>
```

## 💰 Pricing

- Subnets: free.
- Public IPv4: $0.005/hour each (~$3.60/month).
- Cross-AZ data: ~$0.01/GB each direction.

## ✅ Best practices

- 3 AZs in prod, 2 in dev. One subnet per tier per AZ.
- Tag `Tier=public|app|data`.
- Auto-assign public IP off by default.
- Alarm at 80% IP usage.
- Leave spare VPC space for new subnets.
