# 11.1.1 ACM (AWS Certificate Manager): the padlock that renews itself

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [Topic README](../README.md); what DNS and a domain name are; an ALB or CloudFront exists in ShopFast (you don't need one for the labs) |
| **Estimated cost** | Public certificates used on AWS services: **free**. Imported certificates: **free**. 💰 Exportable public certificates: $7 per domain name, $79 per wildcard. 💰 AWS Private CA: $400/month per CA ($50/month in short-lived certificate mode) |
| **Learning outcomes** | Explain TLS and certificates simply, request a DNS-validated certificate, attach it to an ALB and CloudFront, pick a TLS policy, and never be surprised by an expiry again |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, `cert_expiry_check.py --sample`). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> ShopFast's mobile app called `api.shopfast.com`. The certificate was bought from a reseller and **imported** into ACM two years ago.
> It expired at 00:00 IST on a Thursday. Android apps refused the connection. Checkout was down for **3 hours**, ₹1.2 crore of orders lost.
> A free ACM certificate with DNS validation would have renewed itself 45 days earlier, with nobody involved.

---

## 2. 🧠 Simple analogy

The society's **ID-card office** prints official visitor passes.

| ID-card office | ACM |
|---|---|
| A pass with the society's **seal** proves "this person really is from flat B-204" | A **certificate** signed by a trusted CA (Certificate Authority) proves "this server really is `shopfast.com`" |
| Before printing, the office checks you can open the flat's letterbox | **Domain validation**: you prove you control the domain (add a DNS record) |
| Passes have an **expiry date** | Public certificates are valid for **198 days** (since Feb 2026) |
| The office **reprints passes automatically** for active residents | ACM **auto-renews** certificates it issued, if they are in use and the DNS record is still there |
| A pass printed by an outside shop: the office stores it but **won't reprint it** | **Imported** certificates: stored, never renewed by ACM |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **TLS (Transport Layer Security):** the protocol behind `https://`. It **encrypts** traffic and lets the browser **verify** the server's identity. (SSL is its old, retired name.)
- **Certificate (X.509):** a file that says "this public key belongs to `shopfast.com`", signed by a **CA** the browser trusts (ACM uses Amazon Trust Services).
- **Private key:** the secret half. Whoever holds it can pretend to be `shopfast.com`. With ACM, **you never see it**: it stays inside AWS.
- **ACM** issues, stores, deploys and **renews** certificates for AWS services: **ALB/NLB, CloudFront, API Gateway, App Runner, Elastic Beanstalk, Cognito, Amplify**.
- **Validation methods:**
  - **DNS validation (use this):** ACM gives you a CNAME record. Add it once (Route 53 can do it in one click). Renewal is automatic forever.
  - **Email validation:** someone must click a link sent to `admin@`, `webmaster@`… at every renewal. Avoid in production.
- **Names:** one certificate can cover several names (SANs, Subject Alternative Names): `shopfast.com`, `www.shopfast.com`, `*.shopfast.com`. A **wildcard** covers one level only: `*.shopfast.com` covers `api.shopfast.com`, **not** `v2.api.shopfast.com` and **not** `shopfast.com` itself.

### 🟡 Intermediate

- **Validity and renewal (2026 rules):** public certificates are valid **198 days** (the CA/Browser Forum maximum dropped to 200 days on 15 March 2026). ACM starts **managed renewal 45 days before expiry**. Same ARN, so the ALB or CloudFront picks up the new certificate with **zero downtime**.
- **Renewal only works if:** the certificate is **in use** by an AWS service (or was renewed before) **and** the validation CNAME is still in DNS. Deleting that CNAME during a "DNS clean-up" is a classic outage.
- **Certificates are Regional.**
  - ALB in `ap-south-1` → certificate in **`ap-south-1`**.
  - **CloudFront → certificate in `us-east-1`** (N. Virginia), always. API Gateway edge-optimized endpoints too.
  - Multi-Region ShopFast (Mumbai + Singapore) = one certificate **per Region**.
- **ALB HTTPS listener:** port 443 + certificate + **security policy** (which TLS versions and ciphers are allowed). Use `ELBSecurityPolicy-TLS13-1-2-2021-06` or newer (TLS 1.3 + 1.2 only). Add a port 80 listener that **redirects** to 443.
- **SNI (Server Name Indication):** one ALB listener can hold up to **25 certificates** (default) and picks the right one by host name. Useful for `shopfast.com` + `quickcart.in` on one ALB.
- **Key algorithms:** RSA 2048 (most compatible) or **ECDSA P-256/P-384** (smaller, faster handshakes; all modern browsers support it).

### 🔴 Advanced

- **Imported certificates:** for certificates from another CA (e.g. an EV certificate). Free, but **ACM never renews them**. You re-import before expiry. Monitor them.
- **Exportable public certificates (since June 2025):** you can export the certificate **and private key** to run TLS on EC2, containers or on-premises servers. 💰 $7 per domain name, $79 per wildcard per issue/renewal. ACM still renews them; you must re-export and redeploy.
- **AWS Private CA:** your own private CA for **internal** TLS (service mesh mTLS, IoT devices, `*.shopfast.internal`). 💰 $400/month per CA in general-purpose mode, $50/month in short-lived (≤ 7-day certificates) mode. Overkill for most small teams.
- **Certificate Transparency (CT):** every public certificate is published to public CT logs. Anyone can see `staging-admin.shopfast.com` exists. Don't put secret names in certificates.
- **Expiry signals:** CloudWatch metric `DaysToExpiry` (namespace `AWS/CertificateManager`), EventBridge event **"ACM Certificate Approaching Expiration"** (default from 45 days, configurable), AWS Config rule `acm-certificate-expiration-check`, AWS Health notifications.
- **Quotas (default):** 2,500 ACM certificates per Region per year; 10 domain names per certificate (can be raised to 100).
- **End-to-end TLS:** CloudFront → ALB uses HTTPS (origin protocol policy `https-only`). ALB → ECS can be HTTP inside the VPC, or HTTPS if compliance (PCI DSS) asks for encryption everywhere. Aurora connections use the **RDS CA** bundle (`rds-ca-rsa2048-g1`), not ACM.

---

## 4. 🗺️ Architecture diagram

```mermaid
flowchart LR
  B["Browser"] -->|"TLS 1.3<br/>cert: shopfast.com, www<br/>ACM us-east-1"| CF["CloudFront"]
  M["Mobile app"] -->|"TLS 1.3<br/>cert: api.shopfast.com<br/>ACM ap-south-1"| ALB
  CF -->|"https-only origin"| ALB["ALB :443<br/>TLS13-1-2-2021-06<br/>:80 → redirect 443"]
  ALB -->|"HTTP 8080 inside VPC"| ECS["ECS orders-api"]
  R53["Route 53<br/>_x1.shopfast.com CNAME → _y2.acm-validations.aws"] -. "proves ownership<br/>+ every renewal" .-> ACM["ACM"]
  ACM -. "deploys renewed cert<br/>(same ARN)" .-> ALB
  ACM -. "DaysToExpiry < 30" .-> CW["CloudWatch alarm → SNS → on-call"]
```

Renewal timeline for a certificate issued on 1 Jan:

```
Day 0 ──────────────────────────── Day 153 ─────────────── Day 198
issued                             ACM starts renewal       old cert expires
                                   (45 days before)         (new one already live, same ARN)
```

---

## 5. ⚖️ When to use / when NOT to use

| Use ACM public certificates when… | Use something else when… |
|---|---|
| TLS ends at **ALB, NLB, CloudFront, API Gateway, App Runner** | TLS ends **on your EC2 / container itself** → ACM **exportable** cert ($) or Let's Encrypt + certbot |
| You want **zero-touch renewal** | You need EV/OV certificates (company name in cert) → buy from a CA, **import** into ACM, monitor expiry |
| You own the DNS zone (Route 53 or any DNS) | **Internal** names / mTLS between services → **AWS Private CA** (or the service mesh's CA) |
| Cost matters: **free** | Database TLS → use the **RDS CA** bundle, not ACM |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **ACM → Region `ap-south-1` → Request → Request a public certificate.**
2. Names: `api.shopfast.com`, `*.shopfast.com`. Validation: **DNS**. Key algorithm: **ECDSA P-256** (or RSA 2048).
3. Click **Create records in Route 53**. Status turns **Issued** in a few minutes.
4. **EC2 → Load balancers → shopfast-alb → Add listener** HTTPS:443, pick the certificate, policy `ELBSecurityPolicy-TLS13-1-2-2021-06`.
5. For CloudFront: switch Region to **N. Virginia (us-east-1)** and repeat step 1–3 for `shopfast.com`, `www.shopfast.com`.

### 6b. AWS CLI 🟡

```bash
# Request a DNS-validated certificate for the API (in the ALB's Region)
aws acm request-certificate --region ap-south-1 --domain-name api.shopfast.com \
  --subject-alternative-names "*.shopfast.com" --validation-method DNS --key-algorithm EC_prime256v1 \
  --tags Key=Project,Value=shopfast Key=Environment,Value=prod --query CertificateArn --output text
# Expected: arn:aws:acm:ap-south-1:<YOUR_ACCOUNT_ID>:certificate/1a2b3c4d-...

# Show the CNAME record you must add to DNS
aws acm describe-certificate --region ap-south-1 --certificate-arn <CERT_ARN> \
  --query 'Certificate.DomainValidationOptions[0].ResourceRecord' --output table
# Expected: Name _3f1e...api.shopfast.com. | Type CNAME | Value _9ab2...acm-validations.aws.

# Wait until it is issued (returns when Status = ISSUED, fails after ~2 hours)
aws acm wait certificate-validated --region ap-south-1 --certificate-arn <CERT_ARN>
# Expected: no output, exit code 0

# Status, expiry and who uses it
aws acm describe-certificate --region ap-south-1 --certificate-arn <CERT_ARN> \
  --query 'Certificate.[Status,NotAfter,RenewalEligibility,InUseBy]'
# Expected: ["ISSUED", "2027-07-05T23:59:59+05:30", "ELIGIBLE", ["arn:aws:elasticloadbalancing:..."]]

# List certificates expiring soon in this Region (all of them, with expiry dates)
aws acm list-certificates --region ap-south-1 \
  --query 'CertificateSummaryList[].[DomainName,Status,NotAfter,Type]' --output table
# Expected: one row per certificate; Type AMAZON_ISSUED or IMPORTED

# Add an HTTPS listener to the ALB with a modern TLS policy
aws elbv2 create-listener --load-balancer-arn <ALB_ARN> --protocol HTTPS --port 443 \
  --certificates CertificateArn=<CERT_ARN> --ssl-policy ELBSecurityPolicy-TLS13-1-2-2021-06 \
  --default-actions Type=forward,TargetGroupArn=<TG_ARN> --query 'Listeners[0].ListenerArn' --output text
# Expected: arn:aws:elasticloadbalancing:ap-south-1:...:listener/app/shopfast-alb/...
```

Lab scripts: [code/cli/import-selfsigned-cert.sh](code/cli/import-selfsigned-cert.sh) (free, no domain needed), [code/cli/request-public-cert.sh](code/cli/request-public-cert.sh) (needs a domain you own), [code/cli/cleanup.sh](code/cli/cleanup.sh). Read-only audit: [code/cli/cert_expiry_check.py](code/cli/cert_expiry_check.py).

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) requests the certificate, writes the validation records into Route 53, waits for issuance, optionally adds the ALB HTTPS listener + HTTP redirect, optionally issues the CloudFront certificate in `us-east-1`, and alarms on `DaysToExpiry`.

```hcl
resource "aws_acm_certificate" "api" {
  domain_name               = var.domain_name               # api.shopfast.com
  subject_alternative_names = var.subject_alternative_names # ["*.shopfast.com"]
  validation_method         = "DNS"
  key_algorithm             = "EC_prime256v1"

  lifecycle {
    create_before_destroy = true # new cert is attached before the old one is deleted
  }
}

# One CNAME per unique validation record (a wildcard and its base share one)
resource "aws_route53_record" "validation" {
  for_each = { for o in aws_acm_certificate.api.domain_validation_options : o.resource_record_name => o... }
  zone_id  = var.hosted_zone_id
  name     = each.key
  type     = each.value[0].resource_record_type
  records  = [each.value[0].resource_record_value]
  ttl      = 300
  allow_overwrite = true
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- **HTTPS only:** port 80 listeners only **redirect**. CloudFront viewer protocol policy `redirect-to-https`. Add **HSTS** (`Strict-Transport-Security`) with a CloudFront response headers policy.
- **TLS 1.2 minimum**, TLS 1.3 preferred: ALB `ELBSecurityPolicy-TLS13-1-2-2021-06`, CloudFront `TLSv1.2_2021`.
- **Who can touch certificates:** only the platform team role has `acm:DeleteCertificate` and `acm:ImportCertificate`. Protect the validation CNAMEs in Route 53 (separate record set ownership, IaC only).
- No private keys on laptops, in S3 or in Git. If you must export, store the key in Secrets Manager.

### 📈 Scalability & HA
- ACM and TLS termination scale with the ALB/CloudFront. Nothing to size.
- Multi-Region: one certificate per Region (Mumbai ALB, Singapore ALB) + one in `us-east-1` for CloudFront, all from the **same Terraform module**.
- Renewal is in-place (same ARN), so there is no cut-over.

### 👀 Monitoring & alerts
- CloudWatch alarm: `DaysToExpiry < 30` for **every** certificate (AMAZON_ISSUED should never get there; if it does, renewal is broken).
- EventBridge rule on `ACM Certificate Approaching Expiration` and `ACM Certificate Renewal Action Required` → SNS → Slack/on-call.
- AWS Config `acm-certificate-expiration-check` (daysToExpiration 30) across all accounts via a conformance pack.

### 💰 Cost
- ShopFast's 6 public certificates (3 Regions × 2): **$0**.
- Don't export certificates "just in case": $7–$79 per issue **and** per renewal (≈ twice a year with 198-day validity).
- Private CA only when you truly need private PKI (Public Key Infrastructure): $400/month is more than all of ShopFast's KMS keys.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| CloudFront certificate requested in `ap-south-1` | It doesn't appear in the CloudFront dropdown | Request it in **us-east-1** |
| Validation CNAME deleted in a "DNS clean-up" | Renewal fails silently, outage in ~200 days | Keep the CNAME forever, manage it with IaC |
| Email validation in production | Renewal waits for someone to click an email | DNS validation |
| Imported cert with no alarm | Expires, checkout down (the incident above) | `DaysToExpiry` alarm, or replace with an ACM-issued cert |
| `*.shopfast.com` only | `shopfast.com` (apex) shows a certificate error | Add the apex as a SAN |
| Old ALB TLS policy (`ELBSecurityPolicy-2016-08`) | Allows TLS 1.0/1.1, fails PCI scans | `TLS13-1-2-2021-06` or newer |
| Trying to attach an ACM cert to EC2/Nginx directly | Not possible (private key never leaves ACM) | Put an ALB in front, or use an **exportable** certificate |
| Thinking ACM encrypts ALB → app traffic | ALB → ECS is plain HTTP unless you add TLS there | Decide per compliance need |

---

## 9. 🧪 Practice lab

[Lab 1 (Easy)](../labs.md#-lab-1-easy-watch-a-certificate-expire-acm) imports a 7-day self-signed certificate into ACM (free, no domain needed), reads its `DaysToExpiry`, and runs the expiry audit. Optional part B requests a real DNS-validated certificate if you own a domain. Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **You created an ACM certificate in ap-south-1 but can't select it in CloudFront. Why?** CloudFront only uses certificates from **us-east-1**. Request another (free) certificate there.
2. **An ACM-issued certificate did not renew. What are the two usual causes?** It is **not in use** by any AWS service, or the **DNS validation CNAME was removed**. ACM sends Health and EventBridge notices before expiry.
3. **A team runs Nginx on EC2 and wants an ACM certificate. Options?** Put an **ALB** in front (best: free cert, managed TLS), or use an **exportable public certificate** ($) and redeploy it on each renewal. Standard ACM certificates can't be exported.
4. **Compliance wants TLS 1.2+ only on the public API. What do you change?** ALB listener security policy → `ELBSecurityPolicy-TLS13-1-2-2021-06` (or the FIPS / PQ variants if required); CloudFront minimum protocol `TLSv1.2_2021`.
5. **One ALB must serve `shopfast.com` and `quickcart.in`. How?** Add both certificates to the HTTPS listener. The ALB uses **SNI** to pick the right one per request.

---

## 11. 📝 Cheat sheet

- Public certs on AWS services: **free** · validity **198 days** · renews **45 days** before expiry · same ARN.
- **DNS validation** (CNAME stays forever) > email validation.
- CloudFront → **us-east-1**. ALB → same Region as the ALB.
- Imported certs: **never auto-renewed**. Exportable certs: $7 / $79 per issue.
- Wildcard = one level, not the apex. Up to 10 names per cert (raise to 100).
- Alerts: `DaysToExpiry` metric, EventBridge "Approaching Expiration", Config `acm-certificate-expiration-check`.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [11.1.2 KMS](../02-kms/notes.md): the bank-locker vault that holds the keys for data at rest.
