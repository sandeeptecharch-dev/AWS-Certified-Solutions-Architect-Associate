# 2.6 NAT Gateway: Cheat sheet

| | |
|---|---|
| **Level** | Beginner → Advanced (revision) |
| **Prerequisites** | [notes.md](notes.md) |
| **Estimated cost** | Free to read 🙂 (NAT itself: 💰 see below) |

**🎓 Outcome:** revise the NAT gateway in 3 minutes before an interview or exam.

---

## 🧠 One-line analogy

NAT gateway = the **courier desk** by the main gate. Residents (private servers) send parcels out with the desk's return address (Elastic IP). Replies come back. Strangers can't walk in.

## 🔑 The classic setup (zonal NAT)

1. **Elastic IP** allocated
2. **NAT gateway** in a **public** subnet (its subnet routes `0.0.0.0/0 → igw`)
3. **Private** route table: `0.0.0.0/0 → nat-…`
4. Test from the private instance: `ping google.com` / `curl checkip.amazonaws.com` → shows the NAT's EIP

## 📌 Must-remember facts

- Outbound-only for IPv4. Nothing on the internet can start a connection to your private servers.
- Lives in the **VPC console**, not EC2.
- Zonal NAT = **one AZ**. HA = **one NAT per AZ**, each AZ's route table → its own NAT.
- No security group on a NAT gateway. Control egress with **SGs, NACLs**, Network Firewall or DNS Firewall.
- 5 Gbps, auto-scales to 100 Gbps. ~55,000 concurrent connections per IP per destination. Up to 8 IPs (zonal).
- Idle timeout 350 s. Supports TCP, UDP, ICMP.
- No port forwarding, no inbound, not a bastion.
- Private NAT (no EIP) = for overlapping CIDRs via Transit Gateway. Zonal only.
- IPv6 outbound → **egress-only IGW**, not NAT.
- NAT instance = old way: disable **source/destination check**, you manage HA and patching.

## 🌍 Regional NAT gateway (Nov 2025)

| | Zonal | Regional |
|---|---|---|
| Scope | 1 AZ | VPC, spans AZs |
| Public subnet | Required | Not needed |
| Its route table | Yours (public subnet) | Auto-created, `0.0.0.0/0 → IGW` |
| IGW needed | Yes | **Yes** |
| IP modes | Your EIPs | Automatic (AWS IPs or BYOIP via IPAM) or Manual (you pick AZs + EIPs) |
| Private NAT | ✅ | ❌ |
| New-AZ expansion | n/a | ~15–20 min avg, **up to 60 min** (cross-AZ until then) |
| Max per VPC | quota-based | 5 |

Not in the SAA-C03 exam guide at the time of writing. Learn zonal NAT for the exam.

## 💻 CLI

```bash
aws ec2 allocate-address --domain vpc
aws ec2 create-nat-gateway --subnet-id <PUBLIC_SUBNET_ID> --allocation-id <EIPALLOC_ID>
aws ec2 wait nat-gateway-available --nat-gateway-ids <NAT_ID>
aws ec2 create-route --route-table-id <PRIVATE_RT_ID> --destination-cidr-block 0.0.0.0/0 --nat-gateway-id <NAT_ID>
aws ec2 create-nat-gateway --vpc-id <VPC_ID> --availability-mode regional
aws ec2 describe-nat-gateways --filter Name=vpc-id,Values=<VPC_ID>
aws ec2 delete-nat-gateway --nat-gateway-id <NAT_ID>
aws ec2 wait nat-gateway-deleted --nat-gateway-ids <NAT_ID>
aws ec2 release-address --allocation-id <EIPALLOC_ID>       # deleting the NAT does NOT do this
```

## 💰 Pricing (ap-south-1, approx.; confirm on the VPC pricing page)

| Item | Price | Per month |
|---|---|---|
| NAT gateway | ~$0.056/hour | ~$41 each |
| Data processed by NAT | ~$0.056/GB | 1 TB ≈ $57 |
| Elastic IP / public IPv4 | $0.005/hour | ~$3.65 each, even idle |
| Cross-AZ traffic | ~$0.01/GB each way | avoid with NAT per AZ |
| Regional NAT | billed per active AZ | ≈ same as zonal per AZ |
| S3 / DynamoDB gateway endpoint | **free** | the #1 NAT bill fix |

## 👀 Alarms

`ErrorPortAllocation > 0` · `PacketsDropCount` rising · `BytesOutToDestination` for cost trend.

## ✅ Best practices

- Separate `/26` public subnet per AZ just for NATs.
- One private route table per AZ → same-AZ NAT.
- Gateway endpoints for S3 + DynamoDB in every VPC; interface endpoints for ECR/CloudWatch when volume is high.
- Tag and protect EIPs that partners allow-list.
- Dev/staging: one NAT, or created only when needed.
- Lab cleanup order: **delete NAT → wait → release EIP → terminate EC2 → delete VPC** (retry if the VPC says dependencies remain).
