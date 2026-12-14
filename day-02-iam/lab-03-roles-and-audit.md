# Lab 3: Wear a visitor badge (roles) and audit the office

> **City analogy:** You walk to the front desk, the desk checks its **guest list** (trust policy), prints you a **visitor badge** (role) that **expires** (temporary STS credentials), and you try a few doors. Then the **inspector** reviews every ID card in the office (Credentials Report, Last accessed, Access Analyzer).

**Time:** 30 minutes · **Cost:** free · **Where:** AWS CloudShell, signed in as your Lab 1 admin user (**not root**: root cannot assume roles)

## Part A: Create and assume a role

### Task 1: Who am I now?

```bash
bash scripts/whoami.sh
```

You should be the IAM user from Lab 1.

### Task 2: Create the visitor badge

```bash
bash scripts/create-demo-role.sh
```

It creates `CityVisitorRole` with:
- **Trust policy**: anyone in your account who is allowed `sts:AssumeRole` (from `policies/trust-same-account.json`)
- **Permissions**: AWS managed `ReadOnlyAccess`
- **Inline Deny**: `ec2:DescribeInstances` (from `policies/deny-ec2-describe-instances.json`)

Look at it in the console: **IAM** → **Roles** → `CityVisitorRole` → tabs **Permissions** and **Trust relationships**.

### Task 3: Assume it with the CLI

```bash
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
aws sts assume-role \
  --role-arn arn:aws:iam::${ACCOUNT_ID}:role/CityVisitorRole \
  --role-session-name day2-cli \
  --query "Credentials.[AccessKeyId,Expiration]" --output table
```

**Look for:** the key starts with **`ASIA`** (temporary) and there is an **Expiration** time. Long-term user keys start with **`AKIA`**.

### Task 4: Try doors with Python (boto3)

```bash
python3 scripts/assume_role_demo.py
```

**Expect:**

```
  OPEN    ec2:DescribeRegions
  SHUT    ec2:DescribeInstances  -> ... explicit deny
  SHUT    iam:CreateUser  -> ... implicit deny (no Allow)
```

Three outcomes, three lessons: **allowed**, **explicit deny beats ReadOnlyAccess**, **nothing allowed it**.

### Task 5: Switch role in the console
1. Top right → your user name → **Switch role**.
2. Account: your 12-digit ID · Role: `CityVisitorRole` · Display name: `Visitor` → **Switch Role**.
3. Open **EC2 → Instances**: you get an authorization error (the explicit Deny). Open **IAM → Users**: you can read, but **Create user** fails.
4. Top right → **Switch back**.

### Task 6 (read only): The EC2 badge
Open `policies/trust-ec2.json`. This is the trust policy you will use in the EC2 section so an app on a server can read S3 **without any access keys**. The role is delivered to the instance through an **instance profile**.

## Part B: Audit the badge office

### Task 7: Credentials Report

```bash
python3 scripts/iam_audit.py --save credentials-report.csv
```

You should see root and your admin user, with MFA **yes** and no findings. Any **NO MFA** or old key is something to fix today.

Console version: **IAM** → **Credential report** → **Download credentials report**.

### Task 8: Last accessed (Access Advisor)
**IAM** → **Users** → your admin user → **Last Accessed** tab. You see every service your user's policies allow and when you last used each. Hundreds of "Not accessed" services = a hint that `AdministratorAccess` is far more than you need day to day.

CLI version:

```bash
USER_ARN=$(aws sts get-caller-identity --query Arn --output text)
JOB=$(aws iam generate-service-last-accessed-details --arn "$USER_ARN" --query JobId --output text)
sleep 5
aws iam get-service-last-accessed-details --job-id "$JOB" \
  --query "ServicesLastAccessed[?LastAuthenticated!=null].[ServiceNamespace,LastAuthenticated]" \
  --output table
```

### Task 9: IAM Access Analyzer (external access, free)
1. **IAM** → **Access analyzer** → **Create analyzer**.
2. Type: **External access analysis**, zone of trust: **Current account** → **Create**.
3. Wait a minute and open **Findings**. Each finding is a resource (S3 bucket, KMS key, role, SQS queue...) that someone **outside** your account can reach. A new account usually shows none.

> Do **not** create an **unused access** analyzer for this lab: that type is a paid feature.

## Clean up

```bash
bash scripts/cleanup.sh
```

Keep your Lab 1 admin user. You may delete the external access analyzer or keep it (it is free).

## Reflect
- What two policies did `CityVisitorRole` need, and what question did each answer?
- Why is `ASIA...` safer than `AKIA...`?
- Which tool would you open first if your manager asked "does every user have MFA?"

Back to the [Day 2 overview](README.md)
