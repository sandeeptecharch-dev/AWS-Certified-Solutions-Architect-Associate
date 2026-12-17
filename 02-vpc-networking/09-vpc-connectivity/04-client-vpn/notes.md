# 2.9.4 AWS Client VPN: a personal security pass for every remote employee

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [2.9.3 Site-to-Site VPN](../03-site-to-site-vpn/notes.md); basic idea of TLS certificates and SSO (single sign-on) |
| **Estimated cost** | 💰 **Not free.** `ap-south-1`: **$0.15 per hour per subnet association** (~$110/month each) **+ $0.05 per hour per connected user**. Two associations for HA ≈ $219/month before any user connects. |
| **Learning outcomes** | Explain the Client VPN endpoint, client CIDR, association, authorization rules, split tunnel and the three login methods, and design secure staff access for ShopFast |

> ⚠️ This concept is taught with diagrams and a paper exercise. The Terraform in [code/terraform/](code/terraform/) is **reference code**: it passed `terraform validate` but was **not deployed**, because it needs a server certificate in ACM and a SAML identity provider (IAM Identity Center or Okta).

---

## 1. 🎯 Why this matters

> A ShopFast contractor left on Friday. On Tuesday, the security team found he had still connected to the **staging database** over the VPN.
> Everyone used the **same client certificate**. Revoking it meant re-issuing certificates to 300 people, so nobody did.
> Fix: Client VPN with **SAML SSO** (IAM Identity Center). Disable the user in one place, access is gone, and **authorization rules** per group decide who reaches what.

---

## 2. 🧠 Simple analogy

Each employee gets a **personal security pass** to enter the society from home.

| Security pass | Client VPN |
|---|---|
| The society's visitor gate | **Client VPN endpoint** |
| The badge office that checks your ID | **Authentication**: certificate, Active Directory, or **SAML SSO** |
| "Finance staff may enter building D only" | **Authorization rules** (group → destination CIDR) |
| Visitor numbers given at the gate | **Client CIDR** (IPs handed to laptops, e.g. 172.21.0.0/22) |
| Gates on two sides of the society | **Target network associations** (subnets in 2 AZs) |
| Pass used only for office work; personal browsing stays home | **Split tunnel** |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **AWS Client VPN:** a managed, **OpenVPN-based (TLS)** VPN for **people's devices** (laptops, desktops). Users run the AWS VPN Client or any OpenVPN client.
- **S2S VPN vs Client VPN:** S2S connects **networks** (router to AWS). Client VPN connects **one user** (laptop to AWS).
- **Client VPN endpoint:** the AWS resource users connect to. It scales automatically.
- **Client CIDR:** the range of IPs given to connected laptops. Size **/12 to /22**. It must **not overlap** the VPC or any network you route to.

### 🟡 Intermediate

- **Target network association:** a **subnet** where the endpoint places ENIs. Associate **one subnet in each of 2 AZs** for HA. Each association is billed per hour.
- **Authorization rules:** who may reach which CIDR, optionally per **group** (from AD or SAML). Without a rule, nothing is reachable.
- **Endpoint route table:** where traffic can go (VPC CIDR, peered VPCs, on-prem via TGW, or `0.0.0.0/0` for internet through the VPC's NAT).
- **Security groups** on the association ENIs control what the VPN traffic can reach inside the VPC.
- **Authentication methods:**

| Method | How users log in | Good for |
|---|---|---|
| **Mutual authentication** | Client certificate (ACM) | Small teams, machines; hard to revoke per user unless you maintain a revocation list |
| **Active Directory** | AD username/password (+ MFA) via AWS Directory Service | Companies already on AD |
| **Federated SAML 2.0** | SSO via IAM Identity Center, Okta, Entra ID | **ShopFast choice**: groups, MFA, instant off-boarding |

### 🔴 Advanced

- **Split tunnel:** only traffic for routes in the endpoint table goes through the VPN. Default is **full tunnel** (everything, including YouTube, goes through AWS and your NAT bill).
- **Connection logging** to CloudWatch Logs: who connected, from where, for how long.
- **Client connect handler:** a Lambda function that can allow/deny each connection (device posture, time of day, country).
- **Self-service portal** (SAML): users download the client and profile themselves.
- **Session timeout** (8–24 hours), **login banner**, **certificate revocation list** for mutual auth.
- **Reaching on-prem or other VPCs:** add endpoint routes + authorization rules; the VPC must route on (for example via the TGW).
- Alternative for app access without a network-level VPN: **AWS Verified Access** (zero-trust, per-application, no VPN client). Good for web apps; Client VPN still fits SSH, databases and tools.

---

## 4. 🗺️ Architecture diagram

```mermaid
flowchart LR
  subgraph HOME["Staff at home"]
    L1["Dev laptop<br/>gets 172.21.0.10"]
    L2["Support laptop<br/>gets 172.21.0.11"]
  end
  IDP["IAM Identity Center<br/>(SAML, MFA)<br/>groups: devops, support"]
  subgraph AWS["shared-services VPC 10.100.0.0/16 (ap-south-1)"]
    EP["Client VPN endpoint<br/>client CIDR 172.21.0.0/22<br/>split tunnel ON"]
    A1["association<br/>subnet AZ-a"]
    A2["association<br/>subnet AZ-b"]
    EP --- A1
    EP --- A2
  end
  TGW(("Transit Gateway"))
  L1 -- "TLS 443" --> EP
  L2 -- "TLS 443" --> EP
  EP -. "SAML login" .-> IDP
  A1 --> TGW
  A2 --> TGW
  TGW --> STG["staging VPC 10.1.0.0/16<br/>(devops group only)"]
  TGW --> ADM["admin tools 10.100.32.0/20<br/>(support group)"]
```

Authorization rules: `devops` → 10.1.0.0/16 and 10.100.0.0/16; `support` → 10.100.32.0/20 only. Nobody → prod (prod changes go through CI/CD, module 09).

---

## 5. ⚖️ When to use / when NOT to use

| Need | Best choice | Why |
|---|---|---|
| 300 staff need SSH/DB/tools in private subnets | **Client VPN** + SAML | Managed, scales, per-group rules |
| Admins need a shell on an EC2 instance only | **SSM Session Manager** (free) | No VPN, no open ports, full audit |
| Staff need one internal web app | **AWS Verified Access** | Per-app zero trust, no client |
| Office network (many devices) to AWS | **Site-to-Site VPN** | One tunnel for a whole network |
| Very few users, tight budget, lab only | Session Manager port forwarding | Client VPN's association fee runs 24×7 |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. Import or request a **server certificate** in ACM (Certificate Manager), `ap-south-1`.
2. Create an IAM **SAML identity provider** from IAM Identity Center (app "AWS Client VPN").
3. **VPC → Client VPN endpoints → Create:** client CIDR `172.21.0.0/22`, server cert, **user-based authentication → federated**, split tunnel **on**, connection logging **on**, VPC = shared-services, SG = `cvpn-sg`.
4. **Target network associations:** add one subnet in AZ-a and one in AZ-b.
5. **Authorization rules:** `10.1.0.0/16` for group `devops`; `10.100.32.0/20` for group `support`.
6. **Download client configuration** and share via the self-service portal.

### 6b. AWS CLI 🟡

```bash
# Create the endpoint (SAML SSO, split tunnel, logs) - 💰 billing starts at the first association
aws ec2 create-client-vpn-endpoint --client-cidr-block 172.21.0.0/22 \
  --server-certificate-arn arn:aws:acm:ap-south-1:<YOUR_ACCOUNT_ID>:certificate/<CERT_ID> \
  --authentication-options 'Type=federated-authentication,FederatedAuthentication={SAMLProviderArn=arn:aws:iam::<YOUR_ACCOUNT_ID>:saml-provider/shopfast-sso}' \
  --connection-log-options 'Enabled=true,CloudwatchLogGroup=/shopfast/client-vpn' \
  --split-tunnel --vpc-id vpc-0shared2222bbbb --security-group-ids sg-0cvpn1111 \
  --tag-specifications 'ResourceType=client-vpn-endpoint,Tags=[{Key=Name,Value=shopfast-staff-vpn},{Key=Project,Value=shopfast}]' \
  --query 'ClientVpnEndpointId' --output text
# Expected: cvpn-endpoint-0a1b2c3d4e5f67890

# Associate a subnet in each AZ (💰 $0.15/hour each)
aws ec2 associate-client-vpn-target-network --client-vpn-endpoint-id cvpn-endpoint-0a1b2c3d4e5f67890 \
  --subnet-id subnet-0shareda111 --query 'Status.Code' --output text
# Expected: associating

# Let the devops group reach staging only
aws ec2 authorize-client-vpn-ingress --client-vpn-endpoint-id cvpn-endpoint-0a1b2c3d4e5f67890 \
  --target-network-cidr 10.1.0.0/16 --access-group-id <DEVOPS_GROUP_ID> --description "devops to staging" \
  --query 'Status.Code' --output text
# Expected: authorizing

# Who is connected right now?
aws ec2 describe-client-vpn-connections --client-vpn-endpoint-id cvpn-endpoint-0a1b2c3d4e5f67890 \
  --query 'Connections[?Status.Code==`active`].[Username,ClientIp,ConnectionEstablishedTime]' --output text
# Expected: priya@shopfast.example  172.21.0.10  2026-12-17 09:02:11
```

### 6c. Terraform 🔴 (reference, not deployed)

[code/terraform/](code/terraform/) creates the endpoint with SAML auth, split tunnel, logging, session timeout and banner, two associations, group-based authorization rules and routes to staging through the TGW.

```hcl
resource "aws_ec2_client_vpn_endpoint" "staff" {
  description            = "ShopFast staff VPN"
  client_cidr_block      = var.client_cidr               # 172.21.0.0/22, must not overlap any VPC/on-prem
  server_certificate_arn = var.server_certificate_arn
  split_tunnel           = true                          # only AWS-bound traffic uses the VPN
  session_timeout_hours  = 8
  vpc_id                 = var.vpc_id
  security_group_ids     = [aws_security_group.cvpn.id]

  authentication_options {
    type              = "federated-authentication"
    saml_provider_arn = var.saml_provider_arn             # IAM Identity Center / Okta
  }
  connection_log_options {
    enabled              = true
    cloudwatch_log_group = aws_cloudwatch_log_group.cvpn.name
  }
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- **SAML SSO with MFA** via IAM Identity Center. Off-boarding = disable the user once.
- **Group-based authorization rules**, least privilege. No group gets prod.
- SG on the endpoint allows only the needed ports (22, 5432 to staging DBs).
- **Split tunnel on**; connection logs kept 1 year for audits.

### 📈 Scalability & HA
- The endpoint scales automatically. Associate **2 subnets in 2 AZs**.
- Client CIDR sized for peak users: /22 = 1,024 addresses (AWS uses part of it); use /21 or larger if you expect more.

### 👀 Monitoring & alerts
- CloudWatch `AWS/ClientVPN`: `ActiveConnectionsCount`, `AuthenticationFailures`, `CrlDaysToExpiry` (mutual auth).
- Metric filter on connection logs: logins from unexpected countries → alert.
- Alarm: `AuthenticationFailures` > 20 in 5 minutes.

### 💰 Cost (ap-south-1, approx.)

| Item | Monthly |
|---|---|
| 2 associations × $0.15 × 730 h | ~$219 |
| 300 users × 8 h × 22 days × $0.05 | ~$2,640 |
| **Total** | **~$2,860/month** |

Savings: shorter session timeouts (users disconnect when idle), Session Manager for shell-only users, and delete associations in non-prod outside office hours.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Client CIDR overlaps the VPC or home router (192.168.x) | Users can't reach targets | Use a dedicated range (172.21.0.0/22 in our plan) |
| Association added, no **authorization rule** | Connected, but nothing reachable | Add rules per group/CIDR |
| Full tunnel by default | All browsing goes through AWS; NAT bill jumps | Enable split tunnel |
| Internet access expected in full tunnel without route/NAT | No internet while connected | Route `0.0.0.0/0` + rule + NAT in the VPC |
| One shared client certificate | Can't revoke one person | SAML/AD auth, or per-user certs + CRL |
| One association only | AZ outage = no VPN | Two subnets in two AZs |
| Leaving the lab endpoint associated | ~$110/month per association | Disassociate/delete after the lab |

---

## 9. 🧪 Practice lab

Client VPN can't be fully run in a free lab (it needs a certificate and an identity provider, and the associations bill every hour). [Lab 3 Part B](../labs.md#part-b-paper-design-direct-connect--client-vpn) is a **paper design**: client CIDR, associations, authorization rules per group, split tunnel decision and a cost estimate. Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **Remote developers need access to private RDS databases in two VPCs, with corporate SSO and MFA. What do you use?** Client VPN with federated SAML authentication, authorization rules per group, routes to both VPCs (via TGW or peering).
2. **Users connect but can't reach anything. What is the most likely miss?** No authorization rule (or no route) for the destination CIDR.
3. **Connected users lose internet access. Why?** Full tunnel without a `0.0.0.0/0` route/authorization and NAT. Enable split tunnel or add the route.
4. **Difference between Client VPN and Site-to-Site VPN?** Client VPN = individual devices, OpenVPN/TLS, user auth. S2S = networks, IPsec, router to gateway.
5. **Admins only need shell access to EC2. Cheaper option?** SSM Session Manager: no VPN, no open ports, logged.

---

## 11. 📝 Cheat sheet

- Endpoint + client CIDR (/12–/22, no overlap) + associations (2 AZs) + authorization rules + routes + SG.
- Auth: certificate (mutual), AD, SAML SSO. Split tunnel to save money.
- $0.15/h per association + $0.05/h per connection (Mumbai).
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [2.9.5 Direct Connect](../05-direct-connect/notes.md): when the internet is not good enough.
