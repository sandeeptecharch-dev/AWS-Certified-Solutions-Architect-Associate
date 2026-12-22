# 11.4 Network Firewall & Firewall Manager: one checkpost for all traffic, one rulebook for all accounts

| | |
|---|---|
| **Level** | Beginner → Intermediate → Advanced (each concept file labels its parts 🟢 🟡 🔴) |
| **Prerequisites** | [2.4 Route tables](../../02-vpc-networking/04-route-tables/notes.md), [2.6 NAT gateway](../../02-vpc-networking/06-nat-gateway/notes.md), [2.7 Security groups and NACLs](../../02-vpc-networking/07-sg-nacl-flow-logs/README.md), [2.9 Transit Gateway](../../02-vpc-networking/09-vpc-connectivity/README.md); AWS CLI v2 signed in with `aws configure sso`; Python 3 |
| **Estimated cost** | Reading, Lab 1 and Lab 2: **free**. 💰 **Lab 3: about $0.41 per hour.** 💰💰 In production: Network Firewall **~$288/month per endpoint** + $0.065/GB; Firewall Manager **$100/month per policy per Region** |
| **Time** | 3 hours for both concepts and the labs |

> 💰 **Read this before you click "Create firewall".** A Network Firewall endpoint bills **every hour, even with zero traffic**: $0.395/hour in Mumbai. One forgotten 3-AZ firewall costs **~$865 a month**. Don't count on a free tier. Always finish with the 🧹 cleanup, and set an AWS Budget alert first.

**🎓 Learning outcomes.** After this topic you can:

1. Explain what a security group cannot do, and why ShopFast needs a firewall that reads **domain names**.
2. Build a firewall policy with **strict order** and **default deny**, and read its alert logs.
3. Design the **routing** so that requests *and* replies pass the same firewall.
4. Pick between one **central** firewall and a firewall **per VPC**, with real costs.
5. Use **Firewall Manager** to apply one rulebook to every account in an AWS Organization.
6. Answer SAA-C03, DOP-C02 and Security Specialty scenario questions on both services.

> ⚠️ **What was tested.** Everything here was checked **offline only**: `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0), `shellcheck`, the Python helpers on sample data, and the lab scripts against a mock AWS CLI. **Nothing was run on a live AWS account.** Read each script before you run it.

---

## 🎯 Why this topic matters

> **Tuesday, 10:31 AM.** ShopFast's `reviews-service` installs a routine update. One npm package inside it has been poisoned. It reads the app's environment variables and sends them, over normal HTTPS, to `cdn-metrics-sync.example`.
> The security group allowed "443 to anywhere". The NAT gateway passed it on. **Nobody noticed for 19 days.**
> The same week, ShopFast found that the newly acquired **QuickCart** accounts had MySQL open to the whole internet. Nobody had told them the rules.

Two different gaps, two services:

| Gap | Service | What it does |
|---|---|---|
| "We don't check **what leaves**, or what moves **between VPCs**" | **AWS Network Firewall** | Inspects the traffic and blocks what is not on the list |
| "Every account does security **its own way**" | **AWS Firewall Manager** | Pushes one set of firewall rules to all accounts, and reports who breaks them |

## 🧠 The big analogy: the society gate and the federation office

Our VPC is a **gated housing society** (lesson 2.2).

| Real world | AWS | One-line meaning |
|---|---|---|
| 🚪 The guard at each **flat's door** | Security group | Checks who may come to this one flat |
| 🧳 The **checkpost with a baggage scanner** on the only road out | **Network Firewall** | Every bag is scanned, going out and coming in. "Where is this parcel going? Not on our list? It stays." |
| 🏛️ The **federation office** for all the societies in the city | **Firewall Manager** | Writes one rulebook, installs it in every society, and inspects who ignores it |

> 🔑 **Network Firewall inspects packets. Firewall Manager inspects nothing: it manages other firewalls.** Mixing these two up is the most common exam mistake.

## 🗺️ Where they sit in ShopFast

```mermaid
flowchart LR
  subgraph SPOKES["Spoke VPCs"]
    PROD["prod<br/>10.0.0.0/16"]
    DEV["dev<br/>10.2.0.0/16"]
    PAY["payments<br/>10.3.0.0/16"]
  end
  PROD --> TGW(("Transit<br/>Gateway"))
  DEV --> TGW
  PAY --> TGW
  TGW <==>|"every connection"| NFW["🧳 Network Firewall<br/>3 AZs, default deny"]
  TGW --> EGR["Egress VPC<br/>NAT gateways"] --> NET(("Internet"))
  FMS["🏛️ Firewall Manager<br/>(security account)"] -.->|"SG audit: all accounts"| SPOKES
  FMS -.->|"firewall + rules"| QC["QuickCart accounts<br/>own internet gateways"]
  QC --> NET
```

## 📚 Reading path

| Step | File | You learn |
|---|---|---|
| 1 | [01-network-firewall/notes.md](01-network-firewall/notes.md) | Rules, policies, endpoints, routing, central vs per-VPC, cost |
| 2 | [02-firewall-manager/notes.md](02-firewall-manager/notes.md) | Policy types, prerequisites, scope, safe rollout, cost |
| 3 | [labs.md](labs.md) | Easy (offline) → Medium (free AWS resources) → Real-world (💰 one live endpoint) |
| 4 | [solutions.md](solutions.md) | Answers, and why |
| 5 | [cheatsheet.md](cheatsheet.md) | One-page revision |

```
04-network-firewall-firewall-manager/
├── README.md  labs.md  solutions.md  cheatsheet.md
├── 01-network-firewall/
│   ├── notes.md
│   └── code/
│       ├── terraform/     # central firewall on the Transit Gateway + rules/*.rules
│       └── cli/           # nfw-lab.sh, cleanup.sh, egress_sim.py, alert_report.py, nfw_cost.py
└── 02-firewall-manager/
    ├── notes.md
    └── code/
        ├── terraform/     # SG audit policy + distributed Network Firewall policy
        └── cli/           # fms-prereq-check.sh (read-only), fms_report.py
```

## ⚖️ Which "firewall" do I need?

| You want to stop… | Use | Why not the others |
|---|---|---|
| Strangers reaching a server's port | **Security group** | Free, always first |
| SQL injection, bad bots on your website | **AWS WAF** (11.3) | It reads HTTP requests at CloudFront or the ALB |
| A server talking to an unknown website | **Network Firewall** | Security groups know IPs and ports, not domain names |
| DNS lookups of bad domains | **Route 53 Resolver DNS Firewall** | Cheaper, but a program that skips DNS walks past it |
| A DDoS flood | **AWS Shield** (11.3) | Network Firewall is not a DDoS service |
| Any of the above being switched off in one of 40 accounts | **Firewall Manager** | It manages the others from one place |

**Next topic:** detection. Firewalls block what you predicted. **Amazon GuardDuty and Inspector (11.5)** find what you did not: strange behaviour inside ShopFast's accounts, and known holes in its images.
