# 11.1 Data Security (ACM, KMS, Secrets Manager): Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [README.md](README.md) and the three concept notes; AWS CLI v2 signed in with `aws configure sso`; permission for ACM, KMS, Secrets Manager, IAM `SimulateCustomPolicy`, CloudTrail `LookupEvents`; `openssl`; Python 3 with `pip install boto3 cryptography` |
| **Estimated cost** | Lab 1: **$0** (imported certificates are free). Lab 2: 💰 KMS key ~$0.0014/hour until you schedule deletion (then $0). Lab 3: 💰 secret ~$0.0006/hour until deleted. Requests stay inside the KMS free tier. **Total for a 2-hour session: under $0.01.** |
| **Region** | `ap-south-1` (Mumbai) |

**🎓 Outcomes:** read certificate expiry like an SRE, see why imported certs are risky, use envelope encryption and encryption context, spot a dangerous key policy, move a hard-coded password into Secrets Manager, rotate it, and prove least privilege.

> ⚠️ **Cost warning.** Do the labs in one sitting and run every 🧹 Cleanup. Lab 2's key and Lab 3's secret bill per hour until cleaned up. Set an AWS Budget alert at $5 first.
>
> **Untested:** every script and Terraform file was checked offline only (`shellcheck`, `terraform validate`, Python helpers on sample data). Nothing was run against a live AWS account. Read each script before you run it.

**Lab map:**

```
 Lab 1 (ACM)                    Lab 2 (KMS)                         Lab 3 (Secrets Manager)
 openssl ─► 7-day cert          alias/shopfast-lab111 ──────────────► encrypts lab/orders/aurora
   │ import                       │ encrypt + context                   │ get_secret.py (cache)
   ▼                              │ envelope_demo.py (data keys)        │ rotation by hand (labels)
 ACM (IMPORTED, not renewed)      │ key_policy_lint.py                  │ IAM policy simulator
   └► cert_expiry_check.py        └► schedule deletion (7 days)         └► CloudTrail: who read it?
```

---

## 🟢 Lab 1 (Easy): Watch a certificate expire (ACM)

**Goal:** see the difference between an ACM-issued and an imported certificate, and build the habit of checking expiry.

**Cost:** **$0**. No domain needed for Part A and B.

### Part A: paper (5 minutes)

1. ShopFast's CloudFront distribution needs a certificate. In which Region do you request it?
2. `*.shopfast.com` is on the certificate. Which of these are covered: `shopfast.com`, `api.shopfast.com`, `v2.api.shopfast.com`?
3. A certificate was issued on 1 January 2027. When does it expire, and when does ACM start renewing it?

### Part B: import a 7-day certificate (CLI)

```bash
cd 01-acm/code/cli
./import-selfsigned-cert.sh 7                      # openssl cert → ACM import
python3 cert_expiry_check.py --region ap-south-1   # your real certificates
python3 cert_expiry_check.py --sample sample-certs.json --now 2026-12-19T00:00:00+00:00
```

**Steps:**

1. Run `import-selfsigned-cert.sh`. Note `Type`, `RenewalEligibility` and `NotAfter` in the table.
2. In the console, open **ACM → Certificates**: find the lab certificate. What does the console say about renewal?
3. Run `cert_expiry_check.py` against your account. Which severity does the lab certificate get, and why?
4. Run it on `sample-certs.json`. For each HIGH/MEDIUM row, write one sentence: what would you do on Monday morning?
5. Tomorrow: **CloudWatch → Metrics → CertificateManager → DaysToExpiry** shows the lab cert. Create an alarm `< 30`.

**Expected result:** the lab certificate shows `IMPORTED` / `INELIGIBLE`, about 6 days left, flagged **CRITICAL** by the script.

### Part C (optional, needs a domain you own): a real public certificate

```bash
./request-public-cert.sh api.<YOUR_DOMAIN> <YOUR_HOSTED_ZONE_ID>   # creates the CNAME in Route 53 and waits
```

Compare `Type`, `RenewalEligibility` and `NotAfter` with the imported one. (Route 53 hosted zone: 💰 $0.50/month if you don't have one.)

### 🧹 Cleanup

```bash
./cleanup.sh     # deletes the lab certificates in .lab-acm.env
```

---

## 🟡 Lab 2 (Medium): Envelope encryption and a key policy that says no (KMS)

**Goal:** create a customer managed key, encrypt with an encryption context, do envelope encryption of a file bigger than 4 KB, and catch a dangerous key policy before it ships.

**Cost:** 💰 $1/month key billed hourly (~$0.0014/hour). **$0** once scheduled for deletion. Requests are in the free tier.

### Part A: paper (5 minutes)

1. Why can't you call `kms encrypt` on a 2 MB invoice PDF? What do S3 and EBS do instead?
2. After you turn on yearly rotation, do you have to re-encrypt last year's invoices?
3. Your key policy has only one statement: `orders-api-task` role, `kms:*`. List two things that can go wrong.

### Part B: build and test (CLI)

```bash
cd 02-kms/code/cli
./kms-lab.sh                                         # key, alias, rotation, encrypt/decrypt, wrong context, data key
python3 envelope_demo.py selftest                    # offline: envelope encryption with a fake KMS
head -c 200000 /dev/urandom > invoice-1042.pdf       # a 200 KB "invoice"
python3 envelope_demo.py encrypt --key-id alias/shopfast-lab111 --in invoice-1042.pdf
python3 envelope_demo.py decrypt --in invoice-1042.pdf.enc.json --out invoice-copy.pdf
cmp invoice-1042.pdf invoice-copy.pdf && echo "identical"
python3 key_policy_lint.py sample-key-policy-bad.json
aws kms get-key-policy --key-id alias/shopfast-lab111 --query Policy --output text | python3 key_policy_lint.py -
```

**Steps:**

1. Run `kms-lab.sh`. Note the rotation table (`Enabled`, `PeriodDays`, `Next`).
2. Step 5 of the script decrypts with `purpose=invoices` instead of `purpose=coupons`. Why does it fail although the key is the same?
3. Encrypt and decrypt the 200 KB file with `envelope_demo.py`. Open `invoice-1042.pdf.enc.json`: which fields are there, and which one never left your laptop in plaintext?
4. Lint `sample-key-policy-bad.json`. Rewrite it so the linter says `OK` (compare with `sample-key-policy-good.json`).
5. Lint **your lab key's** real policy (the default one). What does the linter say, and is that acceptable for a lab?
6. **CloudTrail → Event history**, filter **Event source = kms.amazonaws.com**. Find your `GenerateDataKey` and the **failed** `Decrypt` (error `InvalidCiphertextException`).

**Expected result:** files are identical after decrypt; the wrong context fails; the bad policy gets 1 CRITICAL + 2 HIGH findings.

### 🧹 Cleanup

> Keep the key until Lab 3 is done if you want Lab 3's secret encrypted with it.

```bash
rm -f invoice-1042.pdf invoice-copy.pdf invoice-1042.pdf.enc.json
./cleanup.sh     # deletes the alias, schedules key deletion in 7 days (no charge while pending)
```

---

## 🔴 Lab 3 (Real-world): Kill the hard-coded password (Secrets Manager)

**Scenario:** the incident from the README. `orders-api` has its DB password in `.env` and in code. Find every leak, move the password into Secrets Manager encrypted with your KMS key, rotate it, and prove only the app role can read it.

**Cost:** 💰 $0.40/secret/month billed hourly (~$0.0006/hour) + a few API calls. Under $0.01.

### Steps

1. **Find the leaks.**
   ```bash
   cd 03-secrets-manager/code/cli
   python3 secret_scan.py sample-app/
   ```
   List each finding and what an attacker could do with it.
2. **Store the secret properly.** `./secrets-lab.sh` (creates `lab/orders/aurora` with a generated 32-character password, encrypted with `alias/shopfast-lab111` if Lab 2's key still exists).
3. **Read it like the app.** The script calls `get_secret.py`. Then see what caching saves:
   ```bash
   python3 get_secret.py --sample sample-secret.json --calls 100000
   ```
4. **Rotation by hand.** Step 3–4 of the script add a new version as `AWSPENDING`, then move `AWSCURRENT` to it. In the table, which version has `AWSPREVIOUS`? Why does AWS keep it?
5. **Least privilege.** Step 5 runs the IAM policy simulator with [least-privilege-policy.json](03-secrets-manager/code/cli/least-privilege-policy.json). Which of the 4 checks are `allowed`, which `implicitDeny`?
6. **Audit.** After 5–15 minutes, run the CloudTrail command the script printed. Which events do you see and who made them?
7. **Fix the code.** Compare `sample-app/app.py` with `sample-app/app_fixed.py`, then run `python3 secret_scan.py sample-app/` again after deleting `app.py` and `config/app.env` in a copy of the folder. The scanner should report 0.
8. **Production follow-up (paper):** the leaked password `Sh0pF@st2023!` was public for 4 minutes. Write the 5-step incident checklist.

**Expected result:** 5 findings in step 1, a secret with 2 versions (`AWSCURRENT`, `AWSPREVIOUS`), simulator `allowed` only for `GetSecretValue` on your own secret.

### 🧹 Cleanup

```bash
./cleanup.sh                          # deletes lab/orders/aurora (7-day recovery window, billing stops)
cd ../../../02-kms/code/cli && ./cleanup.sh   # if you kept the Lab 2 key
```

Check nothing is left: **ACM** (no lab certs), **KMS** (lab key `Pending deletion`), **Secrets Manager** (lab secret `Scheduled for deletion`).

---

**Answers:** [solutions.md](solutions.md)
