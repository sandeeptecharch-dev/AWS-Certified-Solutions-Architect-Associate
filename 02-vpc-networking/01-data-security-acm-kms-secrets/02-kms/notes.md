# 11.1.2 KMS (Key Management Service): the bank-locker vault for ShopFast's data

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [Topic README](../README.md); IAM roles and policies; S3 and RDS basics |
| **Estimated cost** | AWS owned and AWS managed keys: no monthly fee. 💰 Customer managed key: **$1/month** (billed hourly; first two rotations add $1/month each, later rotations free; **no charge while pending deletion**). Requests: **$0.03 per 10,000** symmetric calls, **20,000 free/month**. Lab: **< $0.01** |
| **Learning outcomes** | Explain envelope encryption, pick the right key type, write a key policy that separates admins from users, encrypt S3/RDS/EBS/DynamoDB with one CMK, rotate and safely retire keys, and keep the KMS bill low |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, `envelope_demo.py selftest`, `key_policy_lint.py` on sample policies). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> ShopFast's security team found an Aurora **snapshot shared with an unknown account**. A contractor had shared it "for testing".
> The snapshot was encrypted with the **AWS managed key** `aws/rds`. That key can't be shared with other accounts, so the copy was unreadable. Lucky.
> The real lesson: ShopFast moved to a **customer managed key** with a key policy, so *every* decrypt of orders data now needs explicit permission and shows up in CloudTrail.

---

## 2. 🧠 Simple analogy

The **bank-locker vault** near the society.

| Bank-locker vault | KMS |
|---|---|
| The **master key** never leaves the vault | A **KMS key** never leaves AWS's HSMs (hardware security modules) in plaintext |
| You don't carry gold to the vault every day. You lock gold in **your own small box**, and the vault locks **the box's key** | **Envelope encryption**: data is encrypted with a **data key**; KMS encrypts only the data key |
| The **locker agreement** says who may open the locker and who may only manage the account | The **key policy**: key admins manage, key users encrypt/decrypt |
| The vault **register** records every visit | **CloudTrail** logs every KMS API call |
| Closing a locker has a **waiting period** in case you change your mind | Key deletion waits **7–30 days**. After that, data is gone **forever** |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Encryption at rest:** data on disk is scrambled; without the key it is useless. AWS services do this for you when you pick a KMS key.
- **KMS key** (old name: CMK, customer master key): a logical key with an ID, ARN, alias, policy and key material inside FIPS 140-3 Level 3 HSMs.
- **Three kinds of keys:**

| Key type | Example | Who controls the policy | Rotation | Monthly fee | See it in your account? |
|---|---|---|---|---|---|
| **AWS owned** | DynamoDB default encryption | AWS | AWS | Free | No |
| **AWS managed** | `aws/s3`, `aws/rds`, `aws/ebs`, `aws/secretsmanager` | AWS (you can't edit it) | Every year, automatic | Free (requests billed) | Yes, read-only |
| **Customer managed (CMK)** | `alias/shopfast-data` | **You** | You choose (90–2,560 days) or on demand | **$1/key** | Yes, full control |

- **Symmetric key (default):** one AES-256 key for encrypt and decrypt. Used by almost every AWS service.
- **`Encrypt` / `Decrypt` APIs** take at most **4 KB** of data. Bigger data uses **envelope encryption**.
- **Alias:** a friendly name (`alias/shopfast-data`) that points to a key. Code uses the alias; you can repoint it later.

### 🟡 Intermediate

- **Envelope encryption** (how S3, EBS, RDS really work):
  1. The service calls `GenerateDataKey` → KMS returns a **plaintext data key** + the **same key encrypted** under your KMS key.
  2. The service encrypts your data locally with the plaintext data key (fast, any size), then **throws the plaintext key away**.
  3. It stores the **encrypted data key next to the data**.
  4. To read: `Decrypt` the small data key with KMS, then decrypt the data locally.
  - Why: big data never travels to KMS, KMS calls stay small and cheap, and one KMS key protects millions of data keys.
- **Key policy (the most important part):** every KMS key has exactly one. IAM policies only work for a key **if its key policy allows it** (usually via the statement that trusts the account root `arn:aws:iam::<ACCOUNT_ID>:root`).
  - **Key administrators:** `kms:Create*`, `Describe*`, `Enable*`, `Put*`, `Update*`, `ScheduleKeyDeletion`… but **not** `Decrypt`.
  - **Key users:** `kms:Encrypt`, `Decrypt`, `ReEncrypt*`, `GenerateDataKey*`, `DescribeKey`.
  - **Separation of duties:** the person who can delete the key can't read the data, and the app that reads data can't delete the key.
- **`kms:ViaService` condition:** "the orders-api role may decrypt **only when the call comes through** `rds.ap-south-1.amazonaws.com` or `s3.ap-south-1.amazonaws.com`". A stolen role credential can't decrypt directly.
- **Encryption context:** extra key-value pairs (`{"tenant":"shopfast","purpose":"invoice"}`) bound to the ciphertext. Decrypt fails if the context doesn't match, and it is logged in CloudTrail. S3, Secrets Manager and EBS add their own context automatically.
- **Automatic rotation:** KMS creates new **key material** on a schedule (default 365 days, choose 90–2,560). The key ID and ARN don't change. Old material is kept, so old data still decrypts. **No re-encryption needed.** `RotateKeyOnDemand` rotates right now (e.g. after an incident).
- **Using a CMK with services:** S3 (SSE-KMS), EBS (account-level **EBS encryption by default**), RDS/Aurora (at creation only!), DynamoDB, Secrets Manager, CloudWatch Logs, SQS, SNS, Lambda environment variables, ECR.

### 🔴 Advanced

- **Grants:** temporary, narrow permissions that AWS services create for themselves (EBS attaches a volume, RDS starts an instance). See them with `aws kms list-grants`. Revoke with `revoke-grant` or `retire-grant`.
- **Key deletion:** `ScheduleKeyDeletion` with a **7–30 day** waiting period. During it the key is unusable (good test: if something breaks, `CancelKeyDeletion`). After it, everything encrypted under that key is **unrecoverable**. Prefer **disable** first. Since April 2026 KMS shows **when a key was last used** (console and API) and the condition key `kms:TrailingDaysWithoutKeyUsage` lets you block deletion of recently used keys.
- **Multi-Region keys (`mrk-…`):** the same key material in several Regions, so data encrypted in Mumbai decrypts in Singapore without a cross-Region call. Use for DynamoDB global tables or client-side encryption across Regions. Each replica is billed as a key.
- **Cross-account use:** allow the other account in the key policy **and** give its role an IAM policy. Snapshots encrypted with **AWS managed keys can't be shared**; re-encrypt with a CMK first.
- **Quotas:** cryptographic requests share a per-account, per-Region **requests-per-second** quota (thousands to tens of thousands, depending on Region and key type; see Service Quotas). Heavy S3 workloads hit it → **S3 Bucket Keys** cut KMS calls by up to 99 %.
- **Other key types:** asymmetric RSA/ECC (sign/verify, e.g. signing invoices), **ML-DSA** post-quantum signing keys, HMAC keys (tokens), **imported key material** (BYOK, you manage expiry), **CloudHSM key store** and **external key store (XKS)** for strict regulators. Automatic rotation is for symmetric keys with KMS-generated material only.
- **Data keys outside AWS services:** use the **AWS Encryption SDK** (it handles data key caching, encryption context and the message format) instead of writing your own envelope code.

---

## 4. 🗺️ Architecture diagram

### 4a. Envelope encryption: an invoice PDF to S3

```mermaid
sequenceDiagram
  participant App as orders-api (ECS)
  participant S3 as S3 shopfast-invoices
  participant KMS as KMS alias/shopfast-data
  App->>S3: PutObject invoice-1042.pdf (SSE-KMS)
  S3->>KMS: GenerateDataKey (context: bucket ARN)
  KMS-->>S3: plaintext data key + encrypted data key
  Note over S3: encrypt PDF with data key (AES-256-GCM)<br/>store encrypted PDF + encrypted data key<br/>forget the plaintext key
  App->>S3: GetObject invoice-1042.pdf
  S3->>KMS: Decrypt(encrypted data key)
  KMS-->>S3: plaintext data key (only if key policy + IAM allow)
  S3-->>App: decrypted PDF over TLS
```

### 4b. One key, many services, two kinds of people

```
                    ┌──────────── alias/shopfast-data (CMK, ap-south-1) ────────────┐
 key policy:        │ root account      → enables IAM policies                      │
                    │ role/platform-kms-admin → manage, rotate, schedule deletion    │
                    │                     ✗ no Decrypt                               │
                    │ role/orders-api-task → Encrypt/Decrypt/GenerateDataKey          │
                    │                     only via s3, rds, secretsmanager           │
                    └───────┬──────────────┬────────────────┬──────────────┬────────┘
                            ▼              ▼                ▼              ▼
                     Aurora orders   S3 invoices      Secrets Manager   EBS / CloudWatch Logs
                    (at creation)   (+ Bucket Key)    prod/orders/*     (account default)
```

---

## 5. ⚖️ When to use / when NOT to use

| Choice | Use it when… | Not when… |
|---|---|---|
| **AWS owned key** | Default encryption is enough, no audit needs | You must prove who decrypted what |
| **AWS managed key** (`aws/s3`) | Quick start, single account, free storage | Cross-account sharing (snapshots!), custom policy, custom rotation |
| **Customer managed key** | Production data, audit, separation of duties, cross-account, rotation control | Thousands of tiny per-tenant keys (cost) → use one key + **encryption context** per tenant |
| **Multi-Region key** | Same ciphertext must decrypt in 2+ Regions | Single-Region apps (extra keys = extra cost) |
| **CloudHSM / XKS** | Regulator demands single-tenant HSM or keys outside AWS | Everyone else: more cost, more ops, less availability |
| **Secrets Manager** instead | You need to store and **rotate** a password | (KMS stores **keys**, not passwords) |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **KMS → Customer managed keys → Create key.** Symmetric, Encrypt and decrypt, single-Region.
2. Alias `shopfast-data`. Tags `Project=shopfast`, `DataClass=confidential`.
3. **Key administrators:** your platform/admin role. Untick "Allow key administrators to delete this key" if a separate break-glass role should do that.
4. **Key users:** the `orders-api` task role.
5. After creation: **Key rotation** tab → enable, period 365 days.
6. **S3 → shopfast-invoices → Properties → Default encryption:** SSE-KMS, `alias/shopfast-data`, **Bucket Key: Enable**.

### 6b. AWS CLI 🟡

```bash
# Create a symmetric customer managed key with tags
aws kms create-key --region ap-south-1 --description "ShopFast data at rest (orders, invoices)" \
  --tags TagKey=Project,TagValue=shopfast TagKey=Environment,TagValue=prod --query KeyMetadata.KeyId --output text
# Expected: 1234abcd-12ab-34cd-56ef-1234567890ab

# Give it a friendly alias
aws kms create-alias --region ap-south-1 --alias-name alias/shopfast-data --target-key-id <KEY_ID>
# Expected: no output (success)

# Turn on yearly automatic rotation
aws kms enable-key-rotation --region ap-south-1 --key-id <KEY_ID> --rotation-period-in-days 365
# Expected: no output; check with: aws kms get-key-rotation-status --key-id <KEY_ID>  → "KeyRotationEnabled": true

# Encrypt a small secret (max 4 KB) with an encryption context
aws kms encrypt --region ap-south-1 --key-id alias/shopfast-data --plaintext fileb://coupon-codes.txt \
  --encryption-context purpose=coupons --query CiphertextBlob --output text | base64 -d > coupon-codes.enc
# Expected: no output; coupon-codes.enc is binary ciphertext

# Decrypt it (the key ID is inside the ciphertext; the context must match)
aws kms decrypt --region ap-south-1 --ciphertext-blob fileb://coupon-codes.enc \
  --encryption-context purpose=coupons --query Plaintext --output text | base64 -d
# Expected: the original file contents

# Envelope encryption: get a data key (plaintext + encrypted copy)
aws kms generate-data-key --region ap-south-1 --key-id alias/shopfast-data --key-spec AES_256 \
  --query '{Encrypted:CiphertextBlob,KeyId:KeyId}'
# Expected: {"Encrypted": "AQIDAHh...", "KeyId": "arn:aws:kms:ap-south-1:<YOUR_ACCOUNT_ID>:key/1234abcd-..."}

# Which services hold grants on the key right now?
aws kms list-grants --region ap-south-1 --key-id <KEY_ID> --query 'Grants[].[GranteePrincipal,Operations[0]]' --output table
# Expected: rows like rds.ap-south-1.amazonaws.com | Decrypt (empty in a fresh lab)

# Turn on EBS encryption by default for the Region, with our key
aws ec2 enable-ebs-encryption-by-default --region ap-south-1 --query EbsEncryptionByDefault
aws ec2 modify-ebs-default-kms-key-id --region ap-south-1 --kms-key-id alias/shopfast-data --query KmsKeyId
# Expected: true, then the key ARN
```

Lab scripts: [code/cli/kms-lab.sh](code/cli/kms-lab.sh), [code/cli/cleanup.sh](code/cli/cleanup.sh). Helpers: [code/cli/envelope_demo.py](code/cli/envelope_demo.py) (envelope encryption in 40 lines, `selftest` runs offline), [code/cli/key_policy_lint.py](code/cli/key_policy_lint.py) (finds risky key policy statements).

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) creates `alias/shopfast-data` with a least-privilege key policy (root, admins, users via `kms:ViaService`), rotation, a 30-day deletion window, and an S3 invoices bucket with SSE-KMS, Bucket Key, TLS-only and "wrong key" deny rules.

```hcl
resource "aws_kms_key" "data" {
  description             = "ShopFast data at rest: orders, invoices, secrets"
  enable_key_rotation     = true
  rotation_period_in_days = 365
  deletion_window_in_days = 30          # max safety net
  multi_region            = var.multi_region
  policy                  = data.aws_iam_policy_document.key_policy.json
}

# Key users may decrypt only through these AWS services (not with raw API calls)
condition {
  test     = "StringEquals"
  variable = "kms:ViaService"
  values   = ["s3.${var.region}.amazonaws.com", "rds.${var.region}.amazonaws.com",
              "secretsmanager.${var.region}.amazonaws.com"]
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- **One CMK per data domain and environment** (`shopfast-prod-orders`, `shopfast-prod-logs`), not one per resource and not one for everything.
- **Separation of duties** in the key policy: admins can't decrypt, apps can't delete. Use `kms:ViaService` and encryption context conditions.
- **Never** put `"Principal": "*"` with `kms:*` in a key policy. Run `key_policy_lint.py` in CI.
- SCP (Service Control Policy): deny `kms:ScheduleKeyDeletion` and `kms:PutKeyPolicy` to everyone except the break-glass role.
- Turn on **EBS encryption by default** and require SSE-KMS on buckets with a bucket policy.

### 📈 Scalability & HA
- KMS is Regional and highly available; keys can't be lost by an AZ failure.
- High-volume S3 → **Bucket Keys**. High-volume custom code → **AWS Encryption SDK data key caching**.
- Multi-Region DR (Mumbai → Singapore): **multi-Region keys** or re-encrypt on copy (RDS cross-Region snapshot copy takes a destination key).
- Watch `ThrottlingException` in app logs and the `AWS/Usage` CloudWatch metrics for KMS.

### 👀 Monitoring & alerts
- EventBridge on CloudTrail: `ScheduleKeyDeletion`, `DisableKey`, `PutKeyPolicy` → SNS to security **immediately**.
- CloudWatch metric filter on CloudTrail `Decrypt` with `errorCode = AccessDenied` (someone is probing).
- AWS Config: `kms-cmk-not-scheduled-for-deletion`, `cmk-backing-key-rotation-enabled`; Security Hub controls KMS.3/KMS.4.
- Before deleting a key, check **last used** in the KMS console (2026 feature) and CloudTrail.

### 💰 Cost
- ShopFast: 6 CMKs × $1 = **$6/month** (+ $2/month per key for the first two rotations, then flat).
- Requests: 200 million S3 GETs/month without Bucket Key ≈ 200M × $0.03/10k = **$600**. With Bucket Key ≈ **$6**.
- AWS managed keys are "free" but can't be shared cross-account; the migration later costs more than $1/month.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Key policy without the account root statement | Nobody, not even admins, can manage the key; you need AWS Support | Keep the root "Enable IAM policies" statement |
| Scheduling deletion of a key still in use | After 7–30 days, the data is **gone forever** | Disable first, check last-used, keep 30-day window |
| RDS created with `aws/rds` | Can't share snapshots cross-account; can't change key in place | Snapshot → copy with CMK → restore |
| Expecting rotation to re-encrypt old data | It doesn't need to; old material stays | Nothing to do (and that's the point) |
| Calling `Encrypt` on a 2 MB file | `ValidationException` (4 KB max) | Envelope encryption / Encryption SDK |
| S3 SSE-KMS at high request rates without Bucket Key | KMS throttling + big bill | Enable Bucket Key |
| Giving the app `kms:*` | App can disable or delete keys | Only `Decrypt`/`GenerateDataKey*` + conditions |
| Cross-Region restore with a single-Region key | Can't decrypt in the other Region | Multi-Region key or re-encrypt on copy |

---

## 9. 🧪 Practice lab

[Lab 2 (Medium)](../labs.md#-lab-2-medium-envelope-encryption-and-a-key-policy-that-says-no-kms) creates `alias/shopfast-lab111`, encrypts with an encryption context, does envelope encryption of a file with `envelope_demo.py`, proves that a wrong context fails, lints a bad key policy, and schedules the key for deletion (free while pending). Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **An RDS snapshot encrypted with the default `aws/rds` key must go to the DR account. How?** You can't share AWS managed key snapshots. **Copy** the snapshot with a **customer managed key**, allow the DR account in that key's policy, then share.
2. **Security wants admins who can manage keys but never read data. How?** Key policy: admin statement without `kms:Decrypt`/`GenerateDataKey`; users statement for the app role only. Add an SCP guard on deletion.
3. **S3 with SSE-KMS is getting throttled and the KMS bill is high. Fix?** Enable **S3 Bucket Keys** (one data key per bucket per time window instead of one per object).
4. **After enabling automatic rotation, do you need to re-encrypt existing data?** No. The key ID stays the same and old key material is kept for decryption.
5. **A key was scheduled for deletion by mistake 3 days ago. What now?** `CancelKeyDeletion` (then `EnableKey`). It is still in the waiting period. After the period ends, nothing can recover the data.

---

## 11. 📝 Cheat sheet

- Key types: AWS owned (invisible) · AWS managed (`aws/…`, free, yearly rotation, fixed policy) · **customer managed ($1/month, your policy)**.
- `Encrypt` max **4 KB** → bigger = **envelope encryption** (`GenerateDataKey`).
- Key policy first, IAM second. Separate **admins** and **users**. `kms:ViaService`, encryption context.
- Rotation 90–2,560 days, same key ID, no re-encryption. Deletion wait **7–30 days**, then data is gone.
- $0.03/10k requests, 20k free/month. **Bucket Keys** cut S3 KMS calls ~99 %.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [11.1.3 Secrets Manager](../03-secrets-manager/notes.md): the key cabinet that changes the locks for you.
