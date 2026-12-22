# Lab 2: Read and test the rulebook (policies and the Policy Simulator)

> **City analogy:** Before the badge office prints a keycard, it **tests the card on every door** in a practice building. That practice building is the **IAM Policy Simulator**. Nothing real is opened, created or changed.

**Time:** 25 minutes · **Cost:** free (nothing is created) · **Where:** AWS CloudShell, signed in as your Lab 1 admin user

## Setup: get the files into CloudShell
Either clone your notes repo and `cd days/day-02-iam`, or upload this day's zip with **Actions → Upload file** in CloudShell, then:

```bash
unzip day-02-iam.zip && cd day-02
ls policies scripts
```

## Task 1: Read a policy like an architect
Open `policies/s3-read-one-bucket.json`:

```bash
cat policies/s3-read-one-bucket.json
```

Answer before moving on:
1. Which statement lets you see the **list** of buckets?
2. Why is `ListBucket` on `arn:aws:s3:::city-library` but `GetObject` on `arn:aws:s3:::city-library/*`?
3. Is there a `Principal`? Why not?

<details><summary>Answers</summary>

1. `SeeTheLockerList` (`s3:ListAllMyBuckets` on `*`).
2. Listing is an action on the **bucket** (the locker room). Reading a file is an action on an **object** inside it (`/*` = every file).
3. No. It is an **identity-based** policy: whoever it is attached to *is* the principal.
</details>

## Task 2: Least privilege in action

```bash
RESOURCE='arn:aws:s3:::city-library/map.pdf' \
  bash scripts/simulate-policy.sh policies/s3-read-one-bucket.json -- s3:GetObject s3:PutObject s3:DeleteObject
```

**Expect:** `GetObject` = **allowed**, `PutObject` and `DeleteObject` = **implicitDeny** (nobody said yes).

Now try a different bucket:

```bash
RESOURCE='arn:aws:s3:::some-other-bucket/map.pdf' \
  bash scripts/simulate-policy.sh policies/s3-read-one-bucket.json -- s3:GetObject
```

**Expect:** **implicitDeny**. The keycard only works on the `city-library` building.

## Task 3: Explicit Deny beats Allow
Combine a broad Allow (`s3:*` on the library) with an explicit Deny on deletes:

```bash
RESOURCE='arn:aws:s3:::city-library/map.pdf' \
  bash scripts/simulate-policy.sh \
    policies/s3-full-access-one-bucket.json policies/explicit-deny-delete.json \
    -- s3:GetObject s3:PutObject s3:DeleteObject
```

**Expect:** Get and Put **allowed**, Delete **explicitDeny**.

> **Memory hook:** Deny beats Allow, Allow beats silence.

## Task 4: Permission boundary (the "floors 1 to 3 only" card)
Give a trainee **full admin** (`admin-everything.json`), but set a boundary that only allows S3 and CloudWatch:

```bash
BOUNDARY=policies/permission-boundary-trainee.json \
  bash scripts/simulate-policy.sh policies/admin-everything.json \
    -- s3:ListAllMyBuckets cloudwatch:GetMetricData ec2:RunInstances iam:CreateUser
```

**Expect:** S3 and CloudWatch **allowed**; EC2 and IAM **implicitDeny**. Effective permissions = identity policy **∩** boundary.

Now flip it: boundary alone, no identity policy. Use an empty-ish policy:

```bash
echo '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":"sts:GetCallerIdentity","Resource":"*"}]}' > /tmp/tiny.json
BOUNDARY=policies/permission-boundary-trainee.json \
  bash scripts/simulate-policy.sh /tmp/tiny.json -- s3:ListAllMyBuckets
```

**Expect:** **implicitDeny**. A boundary **never grants** anything on its own.

## Task 5: Conditions (MFA required)

```bash
aws iam simulate-custom-policy \
  --policy-input-list file://policies/require-mfa-to-stop-servers.json \
  --action-names ec2:StopInstances \
  --context-entries "ContextKeyName=aws:MultiFactorAuthPresent,ContextKeyValues=false,ContextKeyType=boolean" \
  --query "EvaluationResults[].[EvalActionName,EvalDecision]" --output table

# same again with MFA present
aws iam simulate-custom-policy \
  --policy-input-list file://policies/require-mfa-to-stop-servers.json \
  --action-names ec2:StopInstances \
  --context-entries "ContextKeyName=aws:MultiFactorAuthPresent,ContextKeyValues=true,ContextKeyType=boolean" \
  --query "EvaluationResults[].[EvalActionName,EvalDecision]" --output table
```

**Expect:** first **implicitDeny**, then **allowed**.

## Task 6: Spot the Principal
Open the three trust policies and the bucket policy:

```bash
grep -l '"Principal"' policies/*.json
```

Only **trust policies** and the **resource-based** bucket policy have a `Principal`. Identity-based policies never do.

## Task 7 (console, optional): Validate with Access Analyzer
**IAM** → **Policies** → **Create policy** → **JSON** → paste any file from `policies/`. Look at the **Policy validator** panel underneath: it shows errors, security warnings and suggestions as you type. Cancel without saving.

## Reflect
- In your own words, what is the difference between **implicitDeny** and **explicitDeny**?
- Which would you use to stop developers creating super-powerful roles: an explicit Deny, or a permission boundary? Why?

Next: [Lab 3: Wear a visitor badge (roles) and audit the office](lab-03-roles-and-audit.md)
