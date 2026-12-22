# 11.4 Network Firewall & Firewall Manager: Cheat sheet

| | |
|---|---|
| **Level** | Quick revision |
| **Prerequisites** | [Network Firewall notes](01-network-firewall/notes.md), [Firewall Manager notes](02-firewall-manager/notes.md) |
| **Estimated cost** | Free (reading). 💰 Prices: Mumbai, December 2026 |
| **Learning outcomes** | Recall both services in 5 minutes |

## One line each

- **Network Firewall:** inspects VPC traffic, reads domain names, drops what isn't allowed.
- **Firewall Manager:** pushes firewall rules to all accounts and reports who breaks them. **Inspects nothing.**

## Network Firewall

```
rule groups → firewall policy → firewall → endpoint per AZ → ROUTE TABLES
```

| Topic | Remember |
|---|---|
| Rule types | Domain list, 5-tuple, Suricata string |
| Order | **Strict**: lowest priority first, then top to bottom |
| Defaults | `aws:drop_established_app_layer_to_server` + `aws:alert_established_app_layer_to_server` |
| `HOME_NET` | Default = firewall's own VPC only. Central firewall: add all spoke CIDRs |
| Symmetry | Request and reply use the same endpoint. TGW: appliance mode. IGW: edge route table |
| SNI can lie | Resolved IP validation, TLS inspection, threat defense |
| Logs | ALERT → CloudWatch, FLOW → S3 |
| Engine | Suricata. Next Generation policies (Nov 2026): firewall engine, then IPS engine |

**Limits:** 5 firewalls and 20 policies per account per Region (adjustable) · 20 stateful rule groups per policy · 30,000 stateful rules per policy · 100 Gbps per AZ · 50 extra VPC endpoints per firewall per AZ · rule group capacity is fixed at creation

## Firewall Manager

| Topic | Remember |
|---|---|
| Needs | Organizations (all features), admin account, **AWS Config everywhere (continuous)**, RAM sharing |
| Policy types | WAF, Shield Advanced, security groups (common, content audit, usage audit), NACL, Network Firewall, DNS Firewall, third-party |
| Scope | OUs, accounts, tags. No list = whole organization 🛑 |
| Remediation | Off = report. On = changes other teams' resources |
| Network Firewall models | Distributed, centralized, import existing (not TGW-attached) |
| Never does | Write your VPC routes |

**Limits:** 50 policies per organization per Region · 20 OUs per policy · 2,500 accounts per policy · 10 administrators

## 💰 Prices (ap-south-1)

| Item | Price | Per month |
|---|---|---|
| Firewall endpoint | $0.395/hour | ~$288 each |
| Traffic | $0.065/GB | $325 per 5 TB |
| Extra endpoint in another VPC | $0.158/hour | ~$115 each |
| TLS (advanced) inspection | +$0.38/hour per endpoint | ~$277 each |
| Active threat defense | +$0.005/GB | $25 per 5 TB |
| Firewall's Transit Gateway attachment | $0.07/hour + $0.02/GB | ~$51 + data |
| Firewall Manager policy | $100/month per Region | $100 each |

> Endpoints bill **with zero traffic**. A forgotten 3-AZ firewall is ~$865 a month.

## CLI

```bash
# What is running (and billing)?
aws network-firewall list-firewalls --query 'Firewalls[].FirewallName' --output text
# Status and endpoint IDs for the route tables
aws network-firewall describe-firewall --firewall-name <NAME> --query 'FirewallStatus'
# Check a rule file without creating it
aws network-firewall create-rule-group --rule-group-name x --type STATEFUL --capacity 100 --rule-group file://rules.json --dry-run
# Firewall Manager: policies, and who breaks them
aws fms list-policies --query 'PolicyList[].[PolicyName,RemediationEnabled]' --output table
aws fms list-compliance-status --policy-id <POLICY_ID>
```

## Pick the right one

| Keyword in the question | Answer |
|---|---|
| "allow only these **domains**" from a VPC | Network Firewall |
| "inspect traffic **between VPCs**" | Network Firewall + Transit Gateway |
| "SQL injection", "HTTP", "bots" | AWS WAF |
| "**all accounts**", "new accounts automatically", "centrally" | Firewall Manager |
| "block **DNS** queries" | Route 53 Resolver DNS Firewall |
| "third-party appliance" | Gateway Load Balancer |
| "prevent the API call" | SCP |

## Best practices

1. Default deny, strict order, narrow allow list.
2. One central firewall, an endpoint in every AZ.
3. Alert mode for two weeks, then drop.
4. S3 and DynamoDB through VPC endpoints, not the firewall.
5. Alarm on many blocks **and** on zero traffic.
6. Firewall Manager: report first, remediate one OU at a time.
7. 🧹 Delete test firewalls the same day.
