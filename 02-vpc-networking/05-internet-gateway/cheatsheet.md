# 2.5 Internet Gateway: Cheat sheet

| | |
|---|---|
| **Level** | Beginner → Advanced (revision) |
| **Prerequisites** | [notes.md](notes.md) |
| **Estimated cost** | Free to read 🙂 |

**🎓 Outcome:** revise the Internet Gateway in 3 minutes before an interview or exam.

---

## 🧠 One-line analogy

IGW = the **main gate** of the housing society. Public IP = the public postal address. The gate guard swaps the public address for the flat number (1:1 NAT).

## 🔑 The 4 keys (all must be true)

1. **IGW attached** to the VPC
2. **Route** `0.0.0.0/0 → igw-` in the subnet's route table
3. **Public IPv4 / Elastic IP** (or IPv6) on the resource
4. **SG + NACL** allow the traffic

## 📌 Must-remember facts

- One IGW per VPC; one VPC per IGW.
- Free, highly available, scales on its own, no bandwidth limit.
- Two-way. NAT gateway = one-way out (and it uses the IGW).
- Egress-only IGW = outbound-only, IPv6 only.
- Can't delete while attached → detach first.
- S3/DynamoDB from private subnets: gateway endpoint, no IGW needed.

## ⚖️ IGW vs NAT vs egress-only IGW

| | IGW | NAT gateway | Egress-only IGW |
|---|---|---|---|
| Direction | In + out | Out only | Out only |
| IP version | IPv4 + IPv6 | IPv4 | IPv6 |
| Hourly cost | Free | ~$0.056/hour (ap-south-1) | Free |
| Lives in | VPC | Public subnet (zonal) | VPC |

## 💻 CLI

```bash
aws ec2 create-internet-gateway
aws ec2 attach-internet-gateway --internet-gateway-id <IGW_ID> --vpc-id <VPC_ID>
aws ec2 create-route --route-table-id <RT_ID> --destination-cidr-block 0.0.0.0/0 --gateway-id <IGW_ID>
aws ec2 describe-internet-gateways --filters Name=attachment.vpc-id,Values=<VPC_ID>
aws ec2 detach-internet-gateway --internet-gateway-id <IGW_ID> --vpc-id <VPC_ID>
aws ec2 delete-internet-gateway --internet-gateway-id <IGW_ID>
aws ec2 create-egress-only-internet-gateway --vpc-id <VPC_ID>
```

## 💰 Pricing (ap-south-1)

- IGW: free.
- Data out to internet: ~$0.1093/GB (first 100 GB/month free across AWS).
- Public IPv4 / EIP: $0.005/hour each, even when idle.

## ✅ Best practices

- Only ALBs and NAT gateways face the IGW. App and data tiers stay private.
- WAF + Shield on internet-facing ALBs and CloudFront.
- Alert on `AttachInternetGateway` in VPCs that should stay offline.
- Use VPC Block Public Access for VPCs that must never reach the internet.
- Release unused Elastic IPs.
