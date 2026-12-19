# LinkedIn post: 11.1 AWS Data Security (ACM, KMS, Secrets Manager)

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the AWS Data Security lesson (ACM, KMS, Secrets Manager).

Image to attach: `linkedin-image.svg` (open in a browser, export as 1200×1200 PNG; a PNG export, `linkedin-image.png`, is included).

---

```text
Monday: our DB password leaked from a .env file on GitHub. Bots found it in 4 minutes.
Thursday: the API certificate expired. Checkout was down for 3 hours. 😬

Same root cause: keys, passwords and certificates were managed by humans with calendars.

🧠 Think of 3 desks at a society office:
ACM = the ID-card office that reprints passes before they expire.
KMS = the bank-locker vault. Master keys never leave it.
Secrets Manager = the key cabinet whose watchman changes the locks every month.

🔍 What each one does:

🔒 ACM (Certificate Manager)
Free TLS certificates for ALB, CloudFront and API Gateway.
DNS validation = auto-renewal 45 days before expiry (certs now last 198 days).
CloudFront certs must be in us-east-1.

🔑 KMS (Key Management Service)
Encrypts S3, EBS, RDS and DynamoDB with envelope encryption.
The key policy decides who uses the key. Admins manage, apps decrypt, nobody does both.
Rotation keeps old key material, so no re-encryption.

🗝️ Secrets Manager
Stores DB passwords and API keys, encrypted with KMS.
Apps read them with an IAM role: no password needed to get the password.
Rotates them on a schedule, with zero downtime using alternating users.

🏭 How ShopFast (10M users) uses them:
CloudFront and the ALB serve HTTPS with free ACM certs that renew themselves.
Orders in Aurora and invoices in S3 use one customer managed key. S3 Bucket Keys cut KMS calls by ~99%.
Each service reads only its own secret, cached for 10 minutes. RDS rotates the master password itself.

⚠️ Mistake to avoid:
Deleting a KMS key "nobody uses".
After the 7-30 day wait, everything encrypted with it is gone forever. Disable it first and check when it was last used.

💬 Where do your team's DB passwords live today: .env, Parameter Store or Secrets Manager? 👇

#AWS #DevOps #CloudSecurity #AWSKMS #SecretsManager #SolutionsArchitect #LearningInPublic #Encryption
```

---

**Character count:** 1872 / 2000 (including spaces, emojis and hashtags; counted as Unicode characters).
