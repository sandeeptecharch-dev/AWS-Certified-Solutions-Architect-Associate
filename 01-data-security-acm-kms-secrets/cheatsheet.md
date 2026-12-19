# 11.1 Data Security (ACM, KMS, Secrets Manager): Cheat sheet

| | |
|---|---|
| **Level** | Quick revision (all levels) |
| **Prerequisites** | The three concept notes |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Recall the three services, their limits, prices, CLI commands and exam cues in 5 minutes |

---

## 🧠 One line each

| Service | Analogy | Protects | Remember |
|---|---|---|---|
| **ACM** | ID-card office that reprints passes before they expire | Data **in transit** | Free public certs, **DNS validation**, auto-renew, **us-east-1 for CloudFront** |
| **KMS** | Bank-locker vault; master keys never leave | Data **at rest** | **Envelope encryption**, key policy first, rotation keeps old material, deletion is final |
| **Secrets Manager** | Key cabinet with a watchman who changes the locks | **Credentials** | IAM role reads it, **rotation**, staging labels, cache in the app |

## 🔢 Numbers that show up in exams and incidents

| Item | Value |
|---|---|
| ACM public cert validity | **198 days** (since Feb 2026; CA/B Forum max 200 days from 15 Mar 2026) |
| ACM managed renewal starts | **45 days** before expiry |
| ACM names per certificate | 10 by default (up to 100) |
| ALB certificates per listener (SNI) | 25 by default |
| KMS `Encrypt` max plaintext | **4 KB** |
| KMS rotation period | 90–2,560 days (default 365) + on-demand |
| KMS deletion waiting period | **7–30 days** (default 30) |
| Secrets Manager max value | **64 KB** |
| Secrets Manager recovery window | 7–30 days (default 30) |
| Secrets Manager fastest rotation | every **4 hours** |
| `GetSecretValue` quota | 10,000 requests/second |
| Parameter Store SecureString | 4 KB standard (free), 8 KB advanced |

## 💰 Prices (ap-south-1, Dec 2026)

| Item | Price |
|---|---|
| ACM public cert on ALB/CloudFront/API Gateway | **Free** |
| ACM imported cert | Free |
| ACM exportable public cert | $7 per name, $79 per wildcard (per issue/renewal) |
| AWS Private CA | $400/month per CA ($50 short-lived mode) |
| KMS customer managed key | **$1/month** (+$1 per each of first 2 rotations, then flat). **$0 while pending deletion** |
| KMS AWS managed / AWS owned key | No monthly fee |
| KMS requests | **$0.03 per 10,000** symmetric; 20,000/month free |
| Secrets Manager | **$0.40/secret/month** (each replica too) + **$0.05 per 10,000** calls |

## 💻 CLI you'll actually use

```bash
# ACM
aws acm request-certificate --domain-name api.shopfast.com --validation-method DNS --key-algorithm EC_prime256v1
aws acm describe-certificate --certificate-arn <ARN> --query 'Certificate.[Status,NotAfter,RenewalEligibility,InUseBy]'
aws acm list-certificates --query 'CertificateSummaryList[].[DomainName,NotAfter,Type]' --output table

# KMS
aws kms create-key --description "ShopFast data" --tags TagKey=Project,TagValue=shopfast
aws kms create-alias --alias-name alias/shopfast-data --target-key-id <KEY_ID>
aws kms enable-key-rotation --key-id <KEY_ID> --rotation-period-in-days 365
aws kms encrypt --key-id alias/shopfast-data --plaintext fileb://f.txt --encryption-context purpose=x
aws kms generate-data-key --key-id alias/shopfast-data --key-spec AES_256
aws kms schedule-key-deletion --key-id <KEY_ID> --pending-window-in-days 30
aws kms cancel-key-deletion --key-id <KEY_ID>

# Secrets Manager
aws secretsmanager create-secret --name prod/orders/aurora --kms-key-id alias/shopfast-data --secret-string file://s.json
aws secretsmanager get-secret-value --secret-id prod/orders/aurora --query SecretString --output text
aws secretsmanager get-random-password --password-length 32 --exclude-punctuation
aws secretsmanager rotate-secret --secret-id prod/orders/aurora --rotation-rules '{"ScheduleExpression":"rate(30 days)"}'
aws rds modify-db-cluster --db-cluster-identifier shopfast-orders --manage-master-user-password
```

## 🎯 Exam cues → answer

| If the question says… | Think… |
|---|---|
| "Certificate not available in CloudFront" | Request it in **us-east-1** |
| "Certificate on EC2 / on-premises" | ALB in front, or ACM **exportable** cert ($), not a standard ACM cert |
| "Imported certificate expiring" | ACM won't renew: re-import, `DaysToExpiry` alarm, EventBridge |
| "Share encrypted RDS snapshot with another account" | Re-encrypt with a **customer managed key**, allow the account in the key policy |
| "Admins manage keys but must not read data" | **Key policy** separation: admin statement without `Decrypt` |
| "S3 SSE-KMS throttling / high KMS cost" | **S3 Bucket Keys** |
| "Encrypt data larger than 4 KB" | **Envelope encryption** / AWS Encryption SDK |
| "Same ciphertext must decrypt in two Regions" | **Multi-Region keys** |
| "Rotate DB password automatically, least effort" | **Secrets Manager** (RDS managed master password) |
| "Cheapest place for config values, no rotation" | **SSM Parameter Store** |
| "Lambda in private subnet can't reach Secrets Manager" | **Interface VPC endpoint** |
| "Keep the secret out of Terraform state" | `ephemeral` resource + `secret_string_wo` / RDS managed password |

## ✅ Best practices (ShopFast checklist)

- [ ] HTTPS everywhere, port 80 redirects, TLS 1.2+ (`ELBSecurityPolicy-TLS13-1-2-2021-06`)
- [ ] DNS-validated ACM certs; validation CNAMEs in IaC; `DaysToExpiry` alarm on every cert
- [ ] One CMK per data domain + environment; rotation on; 30-day deletion window
- [ ] Key policy: root + admins (no decrypt) + users (`kms:ViaService`); SCP blocks key deletion
- [ ] EBS encryption by default; S3 SSE-KMS + Bucket Key; RDS encrypted at creation with a CMK
- [ ] No secrets in Git, images or plain env vars; secret scanning in CI
- [ ] One secret per service per env; read by one role; cached; rotated (30–90 days)
- [ ] EventBridge alerts: `ScheduleKeyDeletion`, `DisableKey`, `PutKeyPolicy`, `RotationFailed`, `DeleteSecret`

**Next topic:** 2.10 Route 53. ACM's DNS validation records live there, and so does every ShopFast name.
