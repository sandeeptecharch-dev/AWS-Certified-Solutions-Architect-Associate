# 2.1 VPC CIDR: Cheat sheet

| | |
|---|---|
| **Level** | Beginner → Advanced (revision) |
| **Prerequisites** | [notes.md](notes.md) |
| **Estimated cost** | Free |

**🎓 Outcome:** answer any CIDR question in under 30 seconds.

---

## 🔑 CIDR in one line

**CIDR = base address + prefix.** `192.168.0.0/16` → base `192.168.0.0`, first 16 bits fixed, 16 bits free. Higher prefix = fewer addresses.

| Old classful | Fixed size | CIDR equivalent |
|---|---|---|
| Class A | 16.7M | `/8` |
| Class B | 65,536 | `/16` |
| Class C | 256 | `/24` |

CIDR allows **any** prefix, so networks fit the need. AWS uses CIDR only.

## 🔑 The 3 formulas

```
Total IPs        = 2 ^ (32 − prefix)
Usable in AWS    = total − 5
Subnets of /N    = 2 ^ (N − VPC prefix)        e.g. /24s in a /16 = 2^8 = 256
```

## 📏 Size table (bold = memorise)

| Prefix | Mask | Total | AWS usable | ShopFast use |
|---|---|---|---|---|
| **/16** | 255.255.0.0 | **65,536** | max VPC | One VPC per environment |
| /17 | 255.255.128.0 | 32,768 | 32,763 | Spare block per VPC |
| /18 | 255.255.192.0 | 16,384 | 16,379 | EKS pod subnet |
| /19 | 255.255.224.0 | 8,192 | 8,187 | |
| **/20** | 255.255.240.0 | **4,096** | **4,091** | App subnet |
| /22 | 255.255.252.0 | 1,024 | 1,019 | |
| **/24** | 255.255.255.0 | **256** | **251** | Public / database subnet |
| /26 | 255.255.255.192 | 64 | 59 | |
| /27 | 255.255.255.224 | 32 | 27 | |
| **/28** | 255.255.255.240 | **16** | **11** | Smallest allowed |

## 🚫 The 5 reserved IPs (subnet `10.0.0.0/24`)

`.0` network · `.1` VPC router · `.2` Amazon DNS · `.3` future use · `.255` broadcast

## 🏠 Ranges

| Range | Note |
|---|---|
| `10.0.0.0/8` | ✅ Best default for companies |
| `172.16.0.0/12` | OK if `10.x` is taken; skip `172.17.0.0/16` (Docker) |
| `192.168.0.0/16` | Labs only (home Wi-Fi clash on VPN) |
| `100.64.0.0/10` | ✅ Secondary CIDR for EKS pods |
| `172.31.0.0/16` | The default VPC, identical everywhere: don't build on it |

## 📋 ShopFast plan

| Env | VPC | Public `/24` | App `/20` | DB `/24` | Pods `/18` |
|---|---|---|---|---|---|
| prod | `10.0.0.0/16` (3 AZ) | `10.0.0-2.0` | `10.0.16/32/48.0` | `10.0.64-66.0` | `100.64.0/64/128.0` |
| staging | `10.1.0.0/16` (3 AZ) | `10.1.0-2.0` | `10.1.16/32/48.0` | `10.1.64-66.0` | same |
| dev | `10.2.0.0/16` (2 AZ) | `10.2.0-1.0` | `10.2.16/32.0` | `10.2.64-65.0` | `100.64.0/64.0` |
| prod-dr | `10.16.0.0/16` (Singapore) | same pattern | | | |
| on-prem / VPN | `172.20.0.0/16`, `172.21.0.0/16` | outside the cloud plan | | | |

## 🌐 IPv4 vs IPv6 in a VPC

| | IPv4 | IPv6 |
|---|---|---|
| Length | 32 bits | 128 bits |
| VPC prefix | `/16`–`/28`, you choose | `/56` (subnet `/64`) |
| Addresses per VPC | ≤ 65,536 | 2^72 |
| Range chosen by | You (RFC 1918) | AWS (or BYOIP) |
| Reachability | Private | Globally unique, public |
| Outbound-only | NAT gateway | Egress-only Internet Gateway |

## 📊 AWS limits

| Item | Value |
|---|---|
| VPC / subnet size | `/16` to `/28` |
| IPv4 CIDRs per VPC | 5 (adjustable) |
| Subnets per VPC | 200 (adjustable) |
| Change primary CIDR / resize subnet | ❌ Not possible |
| IPv6 | `/56` per VPC, `/64` per subnet |

## 💻 Commands

```bash
python3 cidr_calc.py 10.0.0.0/16 --split 20          # local calculator
python3 cidr_overlap.py --file shopfast-cidrs.txt    # overlap check
aws ec2 create-vpc --cidr-block 10.2.0.0/16
aws ec2 create-subnet --vpc-id <VPC_ID> --cidr-block 10.2.16.0/20 --availability-zone ap-south-1a
aws ec2 associate-vpc-cidr-block --vpc-id <VPC_ID> --cidr-block 100.64.0.0/16
aws ec2 describe-subnets --query 'Subnets[].[CidrBlock,AvailableIpAddressCount]'
```

```hcl
cidrsubnet("10.0.0.0/16", 8, 2)        # "10.0.2.0/24"
cidrsubnet("10.0.0.0/16", 4, 1)        # "10.0.16.0/20"
cidrsubnet("100.64.0.0/16", 2, 1)      # "100.64.64.0/18"
cidrhost("10.0.16.0/20", 4)            # "10.0.16.4" (first usable)
```

## 💰 Cost

CIDRs, subnets, calculators: **free**. IPAM Free tier: free. IPAM Advanced: per active IP per hour. A re-IP project after an overlap: very expensive.

## ✅ Best practices

1. Write the company plan **before** the first VPC: `/8` → Region `/12` → VPC `/16`.
2. One `/16` per environment; same layout in every AZ.
3. `/20` app subnets, `/24` public and DB, a spare `/17`.
4. `100.64.0.0/16` secondary for EKS pods.
5. Generate subnets with `cidrsubnet()`; validate inputs.
6. Keep on-prem and VPN ranges in the plan; check overlaps before peering, TGW or VPN.
7. IPAM once you pass ~10 VPCs or several accounts.
8. Alarm when a subnet drops below 15% free IPs.

## 🎯 Exam cues

| Question says… | Answer |
|---|---|
| "usable IPs in /27" | 27 |
| "IPv6 CIDR size for a VPC" | /56, allocated by AWS |
| "IPv6 outbound only" | Egress-only Internet Gateway |
| "largest VPC" | /16 |
| "VPC peering fails, same CIDR" | Overlap: re-IP or PrivateLink |
| "EKS pods out of IPs" | Secondary CIDR `100.64.0.0/16` + custom networking |
| "central CIDR management across accounts" | VPC IPAM |
| "change the VPC CIDR" | Can't: add a secondary or build a new VPC |
