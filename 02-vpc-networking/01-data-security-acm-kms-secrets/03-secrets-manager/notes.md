# 11.1.3 Secrets Manager: the key cabinet that changes the locks for you

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [11.1.2 KMS](../02-kms/notes.md); IAM roles; what an ECS task role or Lambda execution role is |
| **Estimated cost** | 💰 **$0.40 per secret per month** (billed hourly; each replica Region counts as a secret) + **$0.05 per 10,000 API calls**. New accounts can use free-plan credits. Lab: **< $0.01** |
| **Learning outcomes** | Store a secret encrypted with your KMS key, read it from ECS/Lambda/EKS with an IAM role, rotate it with zero downtime, lock it with a resource policy, and choose between Secrets Manager and Parameter Store |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, `secret_scan.py` and `get_secret.py --sample` on sample data). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> A developer committed `.env` with `DB_PASSWORD=Sh0pF@st2023!` to a fork. Bots that scan GitHub found it in **4 minutes**.
> The same password was used by **11 services** and had not changed in 2 years, so rotating it meant a 6-hour, all-hands outage window.
> After the move to Secrets Manager: no password in Git, each service reads `prod/orders/aurora` with its own IAM role, and the password **rotates every 30 days** with nobody awake.

---

## 2. 🧠 Simple analogy

The society's **key cabinet with a watchman**.

| Key cabinet | Secrets Manager |
|---|---|
| Spare flat keys hang in a **locked cabinet**, not under the doormat | Secrets are stored **encrypted with KMS**, not in code, `.env` files or Git |
| The watchman hands a key **only to people with the right badge** | Only IAM principals allowed by **IAM + resource policy** can call `GetSecretValue` |
| Every hand-out goes in the **register** | Every call is in **CloudTrail** |
| Every 30 days the watchman **changes the lock and the key together** | **Rotation**: a Lambda function (or AWS itself) changes the password in the database **and** in the secret |
| The old key works for a short while, so nobody is locked out | Staging labels `AWSCURRENT` / `AWSPREVIOUS` keep the old version briefly during rotation |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Secret:** a name (`prod/orders/aurora`) + an encrypted value (text or JSON, up to **64 KB**) + metadata. Typical JSON: `{"username":"orders_app","password":"…","host":"…","port":5432,"dbname":"orders"}`.
- **Encryption:** always encrypted at rest with KMS. Default key `aws/secretsmanager`; use a **customer managed key** for cross-account access and tighter control.
- **Reading:** your app calls `GetSecretValue` using its **IAM role** (ECS task role, Lambda execution role, EC2 instance profile). No password to get the password.
- **Naming:** use paths: `prod/orders/aurora`, `prod/payments/razorpay-api-key`, `staging/orders/aurora`. IAM policies can then match `prod/orders/*`.
- **Deleting:** a secret is recoverable for **7–30 days** (default 30). `--force-delete-without-recovery` skips that; don't use it in prod.

### 🟡 Intermediate

- **Versions and staging labels:** each change makes a new version. Labels point to versions:
  - `AWSCURRENT`: what apps get by default.
  - `AWSPENDING`: the new value during rotation.
  - `AWSPREVIOUS`: the last good value (handy for rollback).
- **Rotation:** set a schedule (`rate(30 days)` or a cron, as often as **every 4 hours**). The rotation Lambda runs 4 steps: `createSecret` → `setSecret` (change it in the DB) → `testSecret` → `finishSecret` (move `AWSCURRENT`).
  - **Managed rotation (easiest):** for RDS/Aurora, set `ManageMasterUserPassword` and **RDS owns the secret and rotates it**. No Lambda to maintain.
  - **Single user:** the same DB user gets a new password. Tiny window where old connections may fail on reconnect.
  - **Alternating users:** two DB users (`orders_app`, `orders_app_clone`) take turns. **No downtime**; best for busy prod apps.
- **How ShopFast workloads read secrets:**
  - **ECS:** task definition `secrets: [{name: "DB_PASSWORD", valueFrom: "<secret ARN>:password::"}]`. The **task execution role** fetches it at task start. A rotated value needs a new deployment (or read it in code).
  - **Lambda:** the **AWS Parameters and Secrets Lambda Extension** caches values locally (fewer calls, lower cost).
  - **EKS:** **Secrets Store CSI Driver** + AWS provider (ASCP) mounts secrets as files, with IRSA / Pod Identity.
  - **Your code:** AWS SDK + a **cache** (the AWS Secrets Manager caching libraries for Java, Python, Go, .NET). Refresh on auth failure.
- **Secrets Manager vs Parameter Store (SSM):** see section 5. Short version: rotation, cross-Region replicas, resource policies, RDS integration → Secrets Manager. Plain config and cheap non-rotating values → Parameter Store `SecureString`.

### 🔴 Advanced

- **Resource-based policy** on a secret: lets another account read it, or adds deny guard rails (e.g. deny unless `aws:SourceVpce` is ShopFast's VPC endpoint). `BlockPublicPolicy` rejects policies that would make a secret broadly accessible.
- **Private access:** an **interface VPC endpoint** `com.amazonaws.ap-south-1.secretsmanager` (lesson 2.8) keeps calls off the internet, so private subnets with no NAT can still read secrets.
- **Multi-Region replica secrets:** one primary (Mumbai) replicated to Singapore, encrypted with a key in each Region. Rotation in the primary flows to replicas. Each replica is billed as a secret.
- **`BatchGetSecretValue`:** fetch up to 20 secrets in one call at app start.
- **Terraform without leaking the value:** an `ephemeral` random password + `secret_string_wo` (write-only argument, Terraform ≥ 1.11) keeps the password **out of the state file**. Older `random_password` patterns store it in state in plaintext.
- **Quotas:** `GetSecretValue` up to **10,000 requests per second** per account per Region; 500,000 secrets per Region; 64 KB per secret value.
- **Detecting leaks:** Amazon CodeGuru / GitHub secret scanning / `git-secrets` in CI, plus `secret_scan.py` in this lesson. AWS also auto-quarantines **AWS access keys** it finds on public GitHub (`AWSCompromisedKeyQuarantineV3` policy), but not your DB passwords.

---

## 4. 🗺️ Architecture diagram

### 4a. Read path: ECS task gets the Aurora password

```mermaid
flowchart LR
  subgraph VPC["shopfast-prod VPC · private app subnet (no NAT needed)"]
    ECS["ECS task orders-api<br/>task role: GetSecretValue on prod/orders/aurora only"]
    EP["Interface endpoint<br/>secretsmanager"]
    DB[("Aurora PostgreSQL")]
  end
  ECS -->|"1. GetSecretValue (HTTPS)"| EP --> SM["Secrets Manager<br/>prod/orders/aurora"]
  SM -->|"2. Decrypt"| KMS["KMS alias/shopfast-data"]
  SM -->|"3. JSON value"| ECS
  ECS -->|"4. TLS login orders_app"| DB
  SM -. "every call" .-> CT["CloudTrail"]
```

### 4b. Rotation (alternating users), every 30 days

```
 Day 0   AWSCURRENT → v1 (orders_app / pw-A)          apps use orders_app
 Day 30  createSecret : AWSPENDING → v2 (orders_app_clone / pw-B)
         setSecret    : ALTER USER orders_app_clone PASSWORD 'pw-B'
         testSecret   : login with v2 works?  ✅
         finishSecret : AWSCURRENT → v2, AWSPREVIOUS → v1
                        apps that refresh now use orders_app_clone; pw-A still works → no outage
 Day 60  next rotation changes orders_app's password, and so on
```

---

## 5. ⚖️ When to use / when NOT to use

| Need | Best choice | Why |
|---|---|---|
| DB password that must **rotate** | **Secrets Manager** (managed rotation for RDS) | Built-in rotation, versions, RDS integration |
| Third-party API key (Razorpay, SendGrid) | **Secrets Manager** | Resource policy, audit, replicas; custom rotation Lambda if the vendor has an API |
| Feature flags, URLs, non-secret config | **SSM Parameter Store** (String) | Free (standard tier), simple |
| Small secret that never rotates, tight budget | **Parameter Store `SecureString`** | Free standard tier (4 KB), KMS encrypted, no rotation |
| Encryption keys | **KMS** | Keys never leave HSMs; Secrets Manager is for values you need to read |
| TLS certificate for ALB/CloudFront | **ACM** | Auto-renewal |
| Secrets in Kubernetes only, multi-cloud | Secrets Manager + CSI driver, or HashiCorp Vault | Vault if you must be cloud-neutral |

| | Secrets Manager | Parameter Store SecureString |
|---|---|---|
| Price | $0.40/secret/month + $0.05/10k calls | Standard: free (higher throughput: $0.05/10k); Advanced: $0.05/parameter/month |
| Max size | 64 KB | 4 KB (standard), 8 KB (advanced) |
| Rotation | ✅ built in | ❌ (DIY with Lambda + EventBridge) |
| Cross-account (resource policy) | ✅ | ❌ (only advanced tier via sharing) |
| Cross-Region replicas | ✅ | ❌ |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **Secrets Manager → Store a new secret → Credentials for Amazon RDS database** (or "Other type of secret" for an API key).
2. Encryption key: `alias/shopfast-data`. Name: `prod/orders/aurora`. Tags `Project=shopfast`.
3. **Rotation:** enable, every 30 days, "Create a rotation function" (alternating users for prod).
4. **Resource permissions:** add a policy that allows only the `orders-api` task role.
5. For new RDS/Aurora: tick **Manage master credentials in AWS Secrets Manager** when creating the DB instead.

### 6b. AWS CLI 🟡

```bash
# Create a secret encrypted with our KMS key (value from a file, never on the command line)
aws secretsmanager create-secret --region ap-south-1 --name prod/payments/razorpay-api-key \
  --kms-key-id alias/shopfast-data --secret-string file://razorpay.json \
  --tags Key=Project,Value=shopfast Key=Environment,Value=prod --query ARN --output text
# Expected: arn:aws:secretsmanager:ap-south-1:<YOUR_ACCOUNT_ID>:secret:prod/payments/razorpay-api-key-AbCdEf

# Read it (what the app does, with its role)
aws secretsmanager get-secret-value --region ap-south-1 --secret-id prod/payments/razorpay-api-key \
  --query SecretString --output text
# Expected: {"key_id":"rzp_live_xxxxxxxx","key_secret":"<REDACTED>"}

# Generate a strong password (no typing passwords yourself)
aws secretsmanager get-random-password --region ap-south-1 --password-length 32 \
  --exclude-characters '"@/\' --query RandomPassword --output text
# Expected: a 32-character random string

# See versions and staging labels
aws secretsmanager list-secret-version-ids --region ap-south-1 --secret-id prod/orders/aurora \
  --query 'Versions[].[VersionId,VersionStages[0],CreatedDate]' --output table
# Expected: one row AWSCURRENT (+ AWSPREVIOUS after the first rotation)

# Turn on rotation every 30 days with an existing rotation Lambda
aws secretsmanager rotate-secret --region ap-south-1 --secret-id prod/orders/aurora \
  --rotation-lambda-arn <ROTATION_LAMBDA_ARN> --rotation-rules '{"ScheduleExpression":"rate(30 days)"}'
# Expected: {"ARN": "...", "Name": "prod/orders/aurora", "VersionId": "..."}  (rotates once immediately)

# Let RDS own and rotate the master password (no Lambda at all)
aws rds modify-db-cluster --region ap-south-1 --db-cluster-identifier shopfast-orders \
  --manage-master-user-password --master-user-secret-kms-key-id alias/shopfast-data --apply-immediately \
  --query 'DBCluster.MasterUserSecret.SecretArn' --output text
# Expected: arn:aws:secretsmanager:ap-south-1:<YOUR_ACCOUNT_ID>:secret:rds!cluster-...

# Who read the secret in the last day? (CloudTrail management events)
aws cloudtrail lookup-events --region ap-south-1 --lookup-attributes AttributeKey=EventName,AttributeValue=GetSecretValue \
  --max-results 10 --query 'Events[].[EventTime,Username]' --output table
# Expected: rows with time + role session name (e.g. orders-api task ID)
```

Lab scripts: [code/cli/secrets-lab.sh](code/cli/secrets-lab.sh), [code/cli/cleanup.sh](code/cli/cleanup.sh). Helpers: [code/cli/get_secret.py](code/cli/get_secret.py) (app-side reader with a cache), [code/cli/secret_scan.py](code/cli/secret_scan.py) (finds hard-coded secrets in a folder, offline), [code/cli/least-privilege-policy.json](code/cli/least-privilege-policy.json).

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) creates a dedicated KMS key, the secret `prod/orders/aurora` with a **write-only** generated password (never in state), a resource policy, and the least-privilege IAM policy for the ECS task execution role.

```hcl
# Password generated at apply time, never stored in the Terraform state (TF >= 1.11)
ephemeral "aws_secretsmanager_random_password" "db" {
  password_length     = 32
  exclude_punctuation = true
}

resource "aws_secretsmanager_secret_version" "db" {
  secret_id                = aws_secretsmanager_secret.db.id
  secret_string_wo         = jsonencode({ username = var.db_username, password = ephemeral.aws_secretsmanager_random_password.db.random_password })
  secret_string_wo_version = var.secret_version # bump to write a new value
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- **Zero secrets in Git, AMIs, container images or task definitions as plain env vars.** CI runs a secret scanner on every pull request.
- **One secret per service per environment**, each readable by **one role**. No shared "master" password.
- Encrypt with a **CMK**; key policy allows decrypt only `kms:ViaService = secretsmanager.ap-south-1.amazonaws.com`.
- Resource policy: deny `GetSecretValue` unless from ShopFast's VPC endpoint or the expected role.
- **Rotate**: RDS managed rotation for Aurora master users; alternating users for app users; 30–90 days for API keys.

### 📈 Scalability & HA
- Secrets Manager is Regional and multi-AZ. Add **replica secrets** in the DR Region (Singapore).
- **Cache** in the app (TTL 5–15 minutes) and refresh on login failure. 10M users must not mean 10M `GetSecretValue` calls.
- Use the VPC endpoint in **every AZ** you run tasks in.

### 👀 Monitoring & alerts
- EventBridge: `RotationFailed` (Secrets Manager event), `DeleteSecret`, `PutResourcePolicy` → SNS.
- CloudTrail Insights / metric filter on `GetSecretValue` `AccessDenied`.
- AWS Config `secretsmanager-rotation-enabled-check`, `secretsmanager-secret-unused` (90 days), `secretsmanager-using-cmk`.

### 💰 Cost
- ShopFast: 40 secrets × $0.40 = **$16/month** + replicas in Singapore 40 × $0.40 = **$16/month**.
- API calls with caching: ~20M/month × $0.05/10k = **$100/month**. Without caching (one call per request) it would be thousands.
- Non-secret config goes to **Parameter Store** (free) instead.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Secret value passed on the CLI (`--secret-string 'pw'`) | Ends up in shell history and CI logs | `file://` or stdin |
| `GetSecretValue` on every HTTP request | Throttling, cost | Cache with TTL |
| ECS `secrets` env var and rotation | Tasks keep the old password until redeploy → auth failures | Alternating users + periodic redeploy, or read via SDK with cache |
| Rotation Lambda in a private subnet with no route to Secrets Manager | `RotationFailed`, timeout | Interface endpoint (or NAT) + SG to the DB |
| Using `aws/secretsmanager` and sharing cross-account | Other account can't decrypt | Customer managed key + key policy |
| `--force-delete-without-recovery` | Gone immediately, no undo | Default 30-day recovery window |
| `random_password` in Terraform | Password stored in plaintext in state | Ephemeral + `secret_string_wo`, or RDS managed password |
| Wildcard IAM: `secretsmanager:*` on `*` | Any compromised app reads every secret | Exact secret ARN + `GetSecretValue` only |

---

## 9. 🧪 Practice lab

[Lab 3 (Real-world)](../labs.md#-lab-3-real-world-kill-the-hard-coded-password-secrets-manager) scans a sample app for hard-coded secrets, moves the password into Secrets Manager with your KMS key, reads it with `get_secret.py`, simulates a rotation with staging labels, checks least privilege with the IAM policy simulator, and finds the reads in CloudTrail. Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **An Aurora password must rotate every 30 days with the least operational effort. What do you use?** RDS **managed master user password** (`ManageMasterUserPassword`): Secrets Manager stores and rotates it, no Lambda to maintain.
2. **Secrets Manager or Parameter Store for 200 feature flags and 5 DB passwords?** Flags in **Parameter Store** (free), passwords in **Secrets Manager** (rotation).
3. **Lambda in a private subnet with no NAT times out reading a secret. Fix?** Add an **interface VPC endpoint** for Secrets Manager (and allow 443 from the Lambda SG to the endpoint SG).
4. **Another account's Lambda must read one secret. What is needed?** Resource policy on the secret allowing that role, the secret encrypted with a **customer managed KMS key** whose key policy allows that role to decrypt, and an IAM policy in the other account.
5. **After rotation, some ECS tasks fail to connect. Why, and how to avoid it?** They got the password as an env var at start and kept the old one. Use **alternating users** rotation and/or read the secret through the SDK with a cache that refreshes on auth failure.

---

## 11. 📝 Cheat sheet

- $0.40/secret/month + $0.05/10k calls · 64 KB · recovery window 7–30 days.
- Labels: `AWSCURRENT` · `AWSPENDING` · `AWSPREVIOUS`. Rotation: `create → set → test → finish`.
- RDS/Aurora → **managed rotation**. Busy apps → **alternating users**.
- Read with **IAM roles**, cache in the app, VPC endpoint in private subnets.
- Parameter Store = cheap config; Secrets Manager = rotation, replicas, resource policies.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next:** [labs.md](../labs.md): three labs, Easy → Real-world.
