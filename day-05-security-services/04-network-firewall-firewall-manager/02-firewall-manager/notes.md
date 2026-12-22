# 11.4.2 AWS Firewall Manager: the federation office with one rulebook

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [Topic README](../README.md); [11.4.1 Network Firewall](../01-network-firewall/notes.md); [11.2.3 AWS Config](../../02-governance-ssm-cloudtrail-config/03-aws-config/notes.md); basic idea of AWS Organizations |
| **Estimated cost** | 💰 **$100 per policy, per Region, per month**, plus what the policy creates (firewall endpoints ~$288/month each, WAF web ACLs $5/month each) and AWS Config charges. Practice here: **free** (offline tools and a read-only check) |
| **Learning outcomes** | Explain what Firewall Manager does and doesn't do; meet its prerequisites; choose a policy type and scope; roll out safely; predict the bill |

> ⚠️ Code in this folder was checked offline only. It has not been run on a live AWS account. Prices are from the AWS price list, December 2026.

---

## 1. 🎯 Why this matters

> ShopFast bought **QuickCart** and got 12 new AWS accounts overnight. In one of them, MySQL was open to `0.0.0.0/0`. ShopFast's rule against that was a **wiki page**, and QuickCart had never seen it.
> With Firewall Manager, the 12 accounts join an organizational unit and the rules arrive **automatically**. The open MySQL port is on the security team's report the same day.

---

## 2. 🧠 Simple analogy

The **federation office** looks after all the housing societies in the city.

| Federation office | AWS Firewall Manager |
|---|---|
| Writes one **rulebook** for every society | **Firewall Manager policy** |
| "Applies to all societies in the east zone" | **Scope**: accounts, organizational units (OUs), tags |
| A new society joins and gets the rulebook on day one | New accounts and resources are covered automatically |
| The visiting inspector's report | **Compliance status** |
| "Fix it for them" or "just tell me" | **Automatic remediation** on or off |
| The office has no guards of its own | It **manages** WAF, Shield, security groups, NACLs, Network Firewall and DNS Firewall. It inspects no traffic |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **AWS Organizations:** groups many AWS accounts under one **management account**. Accounts sit in folders called **organizational units (OUs)**.
- **Firewall Manager administrator:** the member account that writes the policies. ShopFast uses its **security account**.
- **Policy:** *what* to enforce, *where* (scope), and whether to fix problems.
- **In scope:** the accounts and resources the policy covers.
- **Remediation:** Firewall Manager changes the resource to match the policy.

**What can a policy manage?**

| Policy type | ShopFast example |
|---|---|
| **Security group: content audit** | No group may open SSH or MySQL to the world |
| **Security group: common** | Put the "monitoring" group on every EC2 instance |
| **Security group: usage audit** | Find unused and duplicate groups |
| **Network ACL** | Same first and last NACL rules on every subnet |
| **AWS WAF** | Same web rules on every ALB and CloudFront distribution |
| **Shield Advanced** | DDoS protection on every public load balancer |
| **Network Firewall** | A firewall in each VPC, or one central firewall, or import existing ones |
| **DNS Firewall** | Block bad domains in every VPC |
| **Third-party firewall** | Partner firewalls from AWS Marketplace |

### 🟡 Intermediate

**The five prerequisites.** Most failed setups miss number 3.

1. **AWS Organizations** with **all features** on.
2. The management account names a **Firewall Manager administrator**.
3. **AWS Config** recording in **every** member account and Region, in **continuous** mode, for the types the policy needs.
4. **AWS RAM** (Resource Access Manager) sharing with the organization, for Network Firewall and DNS Firewall policies.
5. Rule groups created in the **administrator account** before you write the policy.

**What must AWS Config record?**

| Policy | Resource types |
|---|---|
| Security group content audit | SecurityGroup, NetworkInterface, Instance |
| Network Firewall | FirewallPolicy, RuleGroup, VPC, InternetGateway, RouteTable, Subnet |
| Network ACL | Subnet, NetworkAcl |

**Scope: be exact**

- By **OU or account**: include *or* exclude.
- By **tag**: ShopFast tags VPCs `InternetFacing=true`.
- 🛑 No include or exclude list means **the whole organization**. With a Network Firewall policy that can mean dozens of paid firewalls.

**Remediation: report first**

| Setting | What happens |
|---|---|
| Off | You get a list of violations. Nothing changes |
| On | Firewall Manager edits resources in other teams' accounts |

### 🔴 Advanced

**1. Network Firewall policies have three models**

| Model | Firewall Manager does | You still do |
|---|---|---|
| **Distributed** | Creates a firewall, subnets and endpoints in every in-scope VPC | Change the VPC route tables |
| **Centralized** | Creates one firewall in one inspection VPC | TGW routing |
| **Import existing** | Adds your rules to firewalls you already have | Routing. ⚠️ TGW-attached firewalls can't be imported |

- That last point shapes ShopFast's design: the **TGW firewall** is owned by Terraform, and Firewall Manager covers the **QuickCart VPCs**, whose `10.0.0.0/16` clashes with prod so they can't join the TGW yet.

**2. Routes are never written for you.** Route management has two modes:
- **Off:** no checks.
- **Monitor:** reports routes that go around the firewall, such as `INTERNET_TRAFFIC_NOT_INSPECTED`. Once on, it can't be turned off for that policy.

**3. Clean-up is off by default.** When a VPC leaves the scope, its firewall **stays and keeps billing**, unless you set `delete_unused_fm_managed_resources = true`. An endpoint that a route table still uses is not removed.

**4. Content audit logic**
- **ALLOW:** every rule must be *inside* the range of your example group.
- **DENY:** no rule may *match* your example group. ShopFast uses this: the example holds SSH, RDP, MySQL, PostgreSQL and Redis open to the world.

**5. Several administrators.** One default administrator plus up to nine more, each limited to certain OUs, Regions or policy types. The WAF team can manage only WAF.

**6. Classic or Next Generation?** The AWS pages used for this lesson don't say that Firewall Manager supports the new Next Generation Network Firewall policies. Test before you plan on it.

---

## 4. 🗺️ Architecture diagram

```mermaid
flowchart LR
  MGMT["Management account<br/>AWS Organizations"] -->|"names admin"| SEC["🏛️ Security account<br/>Firewall Manager"]
  SEC --> P1["Policy 1: SG audit<br/>no world-open admin ports"]
  SEC --> P2["Policy 2: Network Firewall 💰<br/>VPCs tagged InternetFacing"]
  P1 --> OU1["OU: prod"]
  P1 --> OU2["OU: dev"]
  P1 --> OU3["OU: quickcart"]
  P2 ==> OU3
  SEC --> SNS["SNS → security on-call"]
```

**The loop:** Config sees a change → Firewall Manager compares it with the policy → compliant, or a violation → report, or fix.

---

## 5. ⚖️ When to use / when NOT to use

| Situation | Use | Not this |
|---|---|---|
| 40 accounts need the same WAF, SG or firewall rules | **Firewall Manager** | Copying Terraform into 40 repos |
| New accounts must be protected from day one | **Firewall Manager** | A checklist in a wiki |
| One account, or two | **Terraform modules** | Firewall Manager ($100/policy) |
| Check rules that aren't about firewalls (encryption, tags) | **AWS Config** organization rules | Firewall Manager |
| Make an API call impossible | **SCP** (service control policy) | Firewall Manager acts *after* the change |
| Actually inspect packets | **Network Firewall** | Firewall Manager |
| Only want to *find* world-open SSH, cheaply | **Config rule** `restricted-ssh` ([11.2.3](../../02-governance-ssm-cloudtrail-config/03-aws-config/notes.md)) | A $100 policy |

---

## 6. 💻 Hands-on

> 💰 **Don't create a policy just to practise.** The price list charges by the month: $100 per policy. Use the offline tools and the read-only check.

### 6a. Console (short) 🟢

1. **Management account:** Firewall Manager → **Settings** → enter the security account's ID → **Create administrator account**.
2. **Security account:** Firewall Manager → **Security policies** → **Create policy**. Choose the Region.
3. Type: **Security group** → **Auditing and enforcement of security group rules**.
4. Action: **identify resources, don't auto remediate**.
5. Scope: include the OUs. Review. 💰 **Create policy** starts the $100/month fee.
6. Open the policy and read **non-compliant accounts**.

### 6b. AWS CLI 🟡

```bash
# Management account only: name the security account as administrator (API lives in us-east-1)
aws fms associate-admin-account --admin-account <SECURITY_ACCOUNT_ID> --region us-east-1
# Expected: no output (success)

# Is it ready? Expect a short wait
aws fms get-admin-account --region us-east-1
# Expected: {"AdminAccount": "<SECURITY_ACCOUNT_ID>", "RoleStatus": "READY"}

# Let the organization share rule groups (needed for Network Firewall and DNS Firewall policies)
aws ram enable-sharing-with-aws-organization
# Expected: {"returnValue": true}

# Which policies exist in this Region? Each line is 💰 $100/month
aws fms list-policies --region ap-south-1 --query 'PolicyList[].[PolicyName,SecurityServiceType,RemediationEnabled]' --output table
# Expected: | shopfast-prod-sg-no-world-admin-ports | SECURITY_GROUPS_CONTENT_AUDIT | False |

# Who breaks the policy?
aws fms list-compliance-status --policy-id <POLICY_ID> --region ap-south-1 \
  --query 'PolicyComplianceStatusList[].[MemberAccount,EvaluationResults[0].ComplianceStatus,EvaluationResults[0].ViolatorCount]' --output table
# Expected: | 333344445555 | NON_COMPLIANT | 2 |

# Send Firewall Manager notifications to SNS (Terraform has no resource for this)
aws fms put-notification-channel --sns-topic-arn <TOPIC_ARN> --sns-role-name <ROLE_ARN> --region ap-south-1
# Expected: no output (success)
```

**Helper scripts** in [code/cli/](code/cli/):
- [`fms-prereq-check.sh`](code/cli/fms-prereq-check.sh): read-only and free. Checks Organizations, administrator, Config and RAM.
- [`fms_report.py`](code/cli/fms_report.py): `report` reads sample or live compliance data; `cost` predicts the bill.

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) has both ShopFast policies. The Network Firewall policy is **off by default**, and so is remediation.

```hcl
resource "aws_fms_policy" "sg_audit" {
  name                  = "shopfast-prod-sg-no-world-admin-ports"
  resource_type         = "AWS::EC2::SecurityGroup"
  exclude_resource_tags = false
  remediation_enabled   = false # report first, fix later

  include_map {
    orgunit = var.sg_audit_ou_ids
  }
  security_service_policy_data {
    type = "SECURITY_GROUPS_CONTENT_AUDIT"
    managed_service_data = jsonencode({
      type                = "SECURITY_GROUPS_CONTENT_AUDIT"
      securityGroups      = [{ id = aws_security_group.forbidden_example.id }]
      securityGroupAction = { type = "DENY" }
    })
  }
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- The administrator is the **security account**, not the management account.
- An **SCP** stops member accounts from turning off AWS Config. Without Config, Firewall Manager is blind.
- Policies live in Terraform. Two people review every scope change.
- Layers: SCP prevents, Firewall Manager enforces, GuardDuty detects.

### 📈 Scalability & HA
- One policy covers up to 2,500 accounts. New accounts in the OU are included automatically.
- Policies are **Regional**. For the Singapore disaster-recovery Region, create them again there (💰 again).
- If Firewall Manager has a problem, existing firewalls and rules **keep working**. It is not in the traffic path.
- For the distributed model, use one endpoint per AZ in prod. A single endpoint is cheaper, but one AZ failure stops everyone.

### 👀 Monitoring & alerts
- SNS notification channel to the on-call team; findings also go to **Security Hub** (11.6).
- Treat "**0 violations + a dependency problem**" as a failure, not a pass. `fms_report.py` flags it.
- Weekly review: non-compliant accounts, by OU, oldest first.

### 💰 Cost

| ShopFast plan | Calculation | Per month |
|---|---|---|
| SG audit, 40 accounts, Mumbai | 1 × $100 | **$100** |
| Same, plus Singapore | 2 Regions × $100 | **$200** |
| Network Firewall for 6 QuickCart VPCs × 2 AZs | $100 + 12 × $288.35 | **$3,560** + $0.065/GB |

- The fee is **per policy, not per account**. One policy for 40 accounts is good value. Forty small policies are not.
- **Shield Advanced** customers get Firewall Manager WAF and Shield policies without the policy fee. In AWS's own example, security group policies are still charged.
- The big money is the **firewalls the policy creates**. Check the scope before you turn on remediation.
- Plan to move QuickCart onto the TGW firewall: 12 endpoints then go away.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Thinking Firewall Manager inspects traffic | You buy it and stay unprotected | It manages WAF, SGs, Network Firewall… |
| AWS Config off in some accounts | Those accounts look fine but aren't checked | Config everywhere, `fms-prereq-check.sh` |
| Config recording set to **daily** | Firewall Manager needs continuous recording | Use continuous for the needed types |
| Auto-remediation on day one | Production rules disappear at noon | 2–4 weeks report-only, then one OU at a time |
| No include list on a Network Firewall policy | 💰 Firewalls in every VPC of the organization | Always set OUs and a tag |
| Expecting it to write routes | You pay for firewalls that see nothing | VPC owners change routes; use Monitor mode |
| Deleting a policy and keeping the firewalls | Endpoints keep billing | `delete_all_policy_resources = true` |
| Policy only in Mumbai | Singapore has no rules | One policy per Region |

---

## 9. 🧪 Practice lab

[Lab 1](../labs.md) includes a Firewall Manager report to read, with one trap in it. [Lab 2](../labs.md) has the read-only readiness check. **No lab creates a Firewall Manager policy**, because of the $100 fee. Answers: [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **A company has 60 accounts. Every ALB, including future ones, must have the same WAF rules, with the least effort.** Firewall Manager WAF policy with automatic remediation, scoped to the OUs.
2. **What must be in place before Firewall Manager works?** Organizations with all features, an administrator account, AWS Config in every account and Region. RAM sharing for Network Firewall and DNS Firewall policies.
3. **Security groups that allow 0.0.0.0/0 on port 22 must be found and fixed in all accounts.** Firewall Manager security group **content audit** policy, report-only first, then with remediation.
4. **The policy created firewalls in all VPCs, but traffic isn't inspected. Why?** Firewall Manager doesn't change VPC route tables. The owner must route through the endpoints. Monitor mode reports the gap.
5. **Firewall Manager or SCP?** An SCP blocks an API call before it happens. Firewall Manager looks at resources and corrects them after. Use both.

---

## 11. 📝 Cheat sheet

- Manages firewalls, inspects nothing.
- Needs: Organizations (all features) + admin account + Config everywhere (continuous) + RAM.
- Policy = type + scope + remediation. Regional.
- 💰 $100/policy/Region/month + what it creates.
- Report first. Routes are your job.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next:** try the [labs](../labs.md).
