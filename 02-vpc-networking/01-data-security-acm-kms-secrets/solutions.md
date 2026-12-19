# 11.1 Data Security (ACM, KMS, Secrets Manager): Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Check your answers and understand *why* each one is right |

---

## 🟢 Lab 1: ACM

### Part A

1. **us-east-1 (N. Virginia).** CloudFront only reads certificates from there, whatever Region your origin is in.
2. `api.shopfast.com` ✅. `shopfast.com` ❌ (a wildcard doesn't cover the apex: add it as a SAN). `v2.api.shopfast.com` ❌ (a wildcard covers one level only).
3. Validity is **198 days**, so it expires around **18 July 2027**. ACM starts managed renewal **45 days before**, around **3 June 2027**. The ARN stays the same, so ALB and CloudFront pick up the new certificate without a deployment.

### Part B

- The imported lab certificate shows **`Type: IMPORTED`** and **`RenewalEligibility: INELIGIBLE`**. ACM stores it and publishes `DaysToExpiry`, but never renews it. That is exactly how ShopFast's `api.shopfast.com` expired in the README story.
- `cert_expiry_check.py` flags it **CRITICAL** (fewer than 15 days left).
- Sample file, Monday-morning actions:

| Row | Severity | Action |
|---|---|---|
| `api.shopfast.com` IMPORTED, 20 days | HIGH | Replace with a free ACM-issued certificate on the ALB (DNS validation). If an EV cert is a business must, re-import the renewed cert this week and add a `DaysToExpiry` alarm |
| `admin.shopfast.com` AMAZON_ISSUED, 37 days | HIGH | Renewal should have started at 45 days. Check: validation CNAME still in DNS? A CAA record that doesn't allow `amazon.com`? ACM console shows the renewal status and reason |
| `old-promo.shopfast.com` not in use | MEDIUM | Delete it if nothing needs it (unused certificates may not be renewed and clutter audits) |
| `partners.shopfast.com` email validation | MEDIUM | Request a DNS-validated replacement, attach it to the listener, delete the old one |
| `shopfast.com` CloudFront | INFO | Nothing to do |

- The `DaysToExpiry` metric is published once a day, so use a **1-day period** and alarm below 30.

### Part C

The DNS-validated certificate shows `Type: AMAZON_ISSUED`, validity ~198 days, and becomes `RenewalEligibility: ELIGIBLE` once it is in use. **Keep the validation CNAME forever.**

---

## 🟡 Lab 2: KMS

### Part A

1. `Encrypt` accepts at most **4 KB**. S3 and EBS use **envelope encryption**: `GenerateDataKey` returns a data key, the service encrypts the data locally with it, and stores only the **encrypted** data key with the data.
2. **No.** Rotation adds new key material under the same key ID. Old material is kept, so old ciphertext still decrypts. New encryptions use the new material.
3. (a) The app role can **disable or schedule deletion** of the key (one bug or a stolen credential = all data lost after the waiting period). (b) There's **no account-root statement**, so if that role is deleted, nobody can manage the key without AWS Support. Also: no `kms:ViaService` condition, so a stolen credential can decrypt directly.

### Part B

2. The **encryption context** is bound to the ciphertext as additional authenticated data. Decrypt must supply exactly the same pairs, otherwise KMS returns `InvalidCiphertextException`. It is a cheap, logged "purpose check".
3. The `.enc.json` holds `kms_key`, `encrypted_data_key`, `context`, `nonce` and `ciphertext`. The **plaintext data key** never left the laptop and was deleted from memory right after use. Only the 200 KB ciphertext + a small encrypted key are stored; KMS saw only the key, never the invoice.
4. A fixed policy has three statements: **root** (enable IAM), **admins** (manage, no decrypt), **users** (crypto actions with a `kms:ViaService` condition). The partner gets access through their own role in the key policy, never `Principal: "*"`. See `sample-key-policy-good.json`.
5. The default policy has only the **root** statement, so the linter says `OK`. Access is then fully controlled by IAM policies in your account. Fine for a lab; for production add explicit admin and user statements so the key policy itself documents who can do what.
6. CloudTrail shows `CreateKey`, `CreateAlias`, `EnableKeyRotation`, `Encrypt`, `Decrypt` (one success, one with `errorCode: InvalidCiphertextException`) and `GenerateDataKey`. Request parameters include the **encryption context**, never the plaintext.

**Expected linter output for the bad policy:**

```
HIGH      DevTeamFullAccess            kms:* for [...user/rahul.dev]: they can decrypt AND delete the key
MEDIUM    DevTeamFullAccess            IAM user in key policy: prefer roles
MEDIUM    OrdersApiUse                 crypto allowed without kms:ViaService / encryption context condition
CRITICAL  QuickFixForPartner           anyone (Principal *) is allowed with no condition
MEDIUM    QuickFixForPartner           crypto allowed without kms:ViaService / encryption context condition
HIGH      -                            no account-root statement: a mistake can lock everyone out of this key
```

---

## 🔴 Lab 3: Secrets Manager

1. **5 findings:**

| File | Finding | Risk |
|---|---|---|
| `app.py:6` | Password in a connection URL | Anyone with repo access (or a public fork) logs in to the orders DB |
| `app.py:7` | `JWT_SECRET` in code | Attackers can mint valid login tokens for any customer |
| `config/app.env:4` | `DB_PASSWORD` | Same DB password again (shared by 11 services in the story) |
| `config/app.env:5` | Razorpay live key ID | Combined with the secret, payment API access |
| `config/app.env:6` | AWS access key ID (AWS docs example key here) | A real one = account takeover. Apps on AWS should use **IAM roles**, never keys |

3. With a 10-minute cache, 100,000 requests make **1** `GetSecretValue` call instead of 100,000 (≈ $0.50 saved per 100k requests, and no throttling).
4. The original version now has **`AWSPREVIOUS`**, the new one **`AWSCURRENT`**. AWS keeps the previous version so you can roll back fast if the new password doesn't work, and so that apps still holding the old value during alternating-user rotation keep working.
5. Simulator results:

| Action | Resource | Decision | Why |
|---|---|---|---|
| `GetSecretValue` | `lab/orders/aurora` | `allowed` | Exact ARN in the policy |
| `GetSecretValue` | `prod/payments/razorpay-api-key` | `implicitDeny` | Different secret |
| `DeleteSecret` | `lab/orders/aurora` | `implicitDeny` | Action not granted |
| `PutSecretValue` | `lab/orders/aurora` | `implicitDeny` | Apps read; only rotation writes |

6. CloudTrail shows `CreateSecret`, `GetSecretValue` (from `get_secret.py`), `PutSecretValue`, `UpdateSecretVersionStage` ×2 and the `DescribeSecret`/`ListSecretVersionIds` calls, each with your SSO role session as the user. The **secret value is never logged**. You'll also see a KMS `Decrypt` / `GenerateDataKey` with `invokedBy secretsmanager.amazonaws.com`.
7. After the fix, the scanner finds **0**: the code reads `DB_SECRET_ID` from the environment and gets credentials from Secrets Manager through the task role.
8. **Incident checklist for a leaked DB password:**
   1. **Rotate now**: `aws secretsmanager rotate-secret --secret-id prod/orders/aurora` (or change the DB password and update the secret). Assume it is compromised, even after 4 minutes.
   2. **Hunt**: Aurora logs + database activity for logins from unknown IPs since the push; VPC Flow Logs on 5432 (lesson 2.7).
   3. **Remove from Git history** (`git filter-repo`) and ask GitHub to purge caches. Rotation already made it useless, this is hygiene.
   4. **Stop the next one**: secret scanning + push protection on the org, `secret_scan.py`/gitleaks in CI, pre-commit hook.
   5. **Fix the design**: one secret per service, automatic rotation, no shared passwords, SG so only `sg-app` reaches 5432.

---

**Revision:** [cheatsheet.md](cheatsheet.md)
