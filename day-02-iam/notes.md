# 2. IAM (Identity and Access Management)

> **City analogy:** IAM is the city's **ID and badge office**. It prints **ID cards** (users), sorts people into **departments** (groups), hands out **visitor passes** that expire (roles), and writes the **rulebook** that says which doors each keycard can open (policies).

Topics in this section:
- Users, groups, roles and policies
- The root user and MFA
- How to read and write a policy (JSON)
- How AWS decides Allow or Deny (policy evaluation)
- Roles: for services, for other accounts, for outside users
- Identity-based vs resource-based policies
- Permission boundaries
- IAM security tools: Credentials Report, Last accessed, Access Analyzer
- IAM Identity Center (single sign-on)

---

## Part 1: The building blocks

### Authentication vs Authorization

| Word | Question | City analogy |
|---|---|---|
| **Authentication** (AuthN) | *Who are you?* | The guard checks your **ID card** and face at the gate |
| **Authorization** (AuthZ) | *What are you allowed to do?* | Your **keycard** opens some doors and not others |

IAM handles both. Passwords, access keys and MFA prove **who** you are. Policies decide **what** you can do.

### IAM is global and free
- IAM is a **global** service: users, groups, roles and policies apply in **every Region**. The console shows "Global".
- IAM itself costs **nothing**. You pay only for the resources people create.

> **Analogy:** Your city ID card works in every neighbourhood, and the badge office never charges for printing it.

---

### The root user (the master key)
- Created when you open the account. Signs in with the **email address** and password.
- Has **full power** that **cannot be limited** by IAM policies inside the account.
- AWS now **requires MFA** for root users (enforced across all account types since 2025). Passkeys and security keys are supported.
- Use it only for **root-only tasks**: change account settings or email, close the account, change the support plan, restore access when admins are locked out.
- **Never** create access keys for root.

> **Analogy:** The master key to the whole city hall. It stays in the safe. Daily work uses named keycards.

---

### IAM users (ID cards for people)
- A **user** = one person (or, rarely, one legacy app) with long-term credentials.
- Two kinds of credentials:

| Credential | Used for | Analogy |
|---|---|---|
| **Password** (+ MFA) | AWS Management Console | Showing your ID card at the front desk |
| **Access key** (Access Key ID + Secret Access Key) | CLI, SDKs, API | A **PIN** for the automated side door |

- A user starts with **zero permissions**. Nothing is allowed until a policy says so.
- Each user can have up to **2 access keys** (so you can rotate one while the other still works).
- Today AWS recommends **IAM Identity Center** for human sign-in and **roles** for apps. IAM users are for special cases (and for learning).

> **Golden rule:** One physical person = one identity. **Never share** a user or its keys.

### IAM groups (departments)
- A **group** is a collection of **users**. Attach policies to the group; every member gets them.
- A user can be in **many groups** (up to 10).
- Groups **cannot contain other groups** (no nesting).
- A group is **not** an identity: you cannot sign in as a group, and it cannot be named as a `Principal` in a policy.

> **Analogy:** The Finance department's keycards open the vault floor. Join Finance and your card opens those doors. Leave Finance and it stops.

### IAM roles (visitor passes that expire)
- A **role** has permissions but **no password and no long-term keys**.
- Someone or something **assumes** the role and gets **temporary credentials** from **AWS STS** (Security Token Service). They expire (15 minutes to 12 hours; default 1 hour).
- Every role has **two policies**:
  1. **Trust policy**: *who* is allowed to pick up this pass (the principal).
  2. **Permissions policy**: *what* the pass lets you do.

> **Analogy:** A **visitor badge** at the front desk. The desk checks the guest list (trust policy), prints a badge for certain floors (permissions policy), and the badge stops working at 6 pm (temporary credentials).

#### Common uses of roles

| Who assumes it | Example | Exam phrase |
|---|---|---|
| **An AWS service** | EC2 instance reads from S3; Lambda writes to DynamoDB | "Give the application on EC2 access to S3" |
| **Another AWS account** | Auditors in account B read logs in account A | "Cross-account access" |
| **A user in your account** | Admin "switches role" to a break-glass role | "Temporarily elevate permissions" |
| **Outside users (federation)** | Staff sign in with Microsoft Entra ID / Okta (SAML), or app users with Google / Cognito (web identity) | "Users already have corporate credentials" |

**EC2 + role = instance profile.** The role is attached to an EC2 instance through an **instance profile**. The app on the instance gets rotating temporary keys from the instance metadata automatically. **No keys in code, ever.**

> **Analogy:** Instead of taping a house key under the doormat (keys in code), the building gives the delivery robot a fresh badge each morning that expires each night.

---

## Part 2: Policies (the rulebook)

A **policy** is a JSON document. Each **statement** is one rule.

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ReadOneBucket",
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:ListBucket"],
      "Resource": [
        "arn:aws:s3:::city-library",
        "arn:aws:s3:::city-library/*"
      ],
      "Condition": {
        "IpAddress": { "aws:SourceIp": "203.0.113.0/24" }
      }
    }
  ]
}
```

| Element | Meaning | City analogy |
|---|---|---|
| `Version` | Policy language version. Always `"2012-10-17"` | Rulebook edition |
| `Sid` | Optional label | Rule number |
| `Effect` | `Allow` or `Deny` | Open or keep shut |
| `Principal` | **Who** (only in resource-based and trust policies) | Whose card |
| `Action` | Which API calls, e.g. `s3:GetObject`, `ec2:*` | Which doors |
| `Resource` | Which things, by **ARN** | Which building |
| `Condition` | When it applies (IP, MFA, time, tags, Region) | "Only during office hours" |

> **Memory hook: "PEARC"** → **P**rincipal, **E**ffect, **A**ction, **R**esource, **C**ondition.

**ARN** (Amazon Resource Name) is the full address of a resource:
`arn:aws:s3:::city-library/report.pdf` or `arn:aws:iam::123456789012:role/AppRole`.

### Types of policies

| Type | Who writes it | Notes |
|---|---|---|
| **AWS managed** | AWS | e.g. `AdministratorAccess`, `ReadOnlyAccess`, `AmazonS3ReadOnlyAccess`. Easy, but often broad. |
| **Customer managed** | You | Reusable, versioned (up to 5 versions). **Best practice** for least privilege. |
| **Inline** | You, inside one user, group or role | One-to-one, deleted with the identity. Use rarely. |

### Identity-based vs resource-based

| | Identity-based | Resource-based |
|---|---|---|
| Attached to | User, group, role | The resource (S3 bucket, SQS queue, KMS key, Lambda function...) |
| Has `Principal`? | No (the identity *is* the principal) | **Yes**, says who may access |
| Analogy | Rules printed **on your keycard** | A sign **on the door**: "Staff of Account B may enter" |
| Cross-account | Needs a role to switch into | Can grant another account directly (no role switch) |

A **role trust policy** is a special resource-based policy on the role.

---

## Part 3: How AWS decides (policy evaluation)

When a request arrives, AWS gathers every relevant policy and walks through this:

1. **Default: Deny.** Everything starts as an implicit deny.
2. Is there an **explicit Deny** anywhere? → **DENY.** Stop. Nothing can override it.
3. Is there an **Allow** (identity-based or resource-based)? → **ALLOW** (as long as no guardrail blocks it).
4. Otherwise → **implicit deny**.

Guardrails that can only **limit**, never grant:
- **Permission boundary** (on a user or role)
- **Session policy** (passed when assuming a role)
- **SCPs / RCPs** from AWS Organizations (covered in the multi-account section)

> **Memory hook:** **"Deny beats Allow, Allow beats silence."**
>
> **Analogy:** A door opens only if someone wrote "allow" in the rulebook **and** nobody anywhere wrote "keep shut". One "keep shut" sign on the door beats any number of "allow" stamps on your card.

### Permission boundaries
- A managed policy set as the **maximum** a user or role can ever get.
- Effective permissions = **identity policy ∩ boundary** (only what both allow).
- Typical use: let developers **create their own roles** without letting them create a role more powerful than themselves.

> **Analogy:** A trainee's keycard is printed "valid on floors 1 to 3 only". Even if a manager stamps "all floors" on it, the card still stops at floor 3.

---

## Part 4: Protecting identities

### Password policy (account-wide)
Set minimum length, require upper/lower case, numbers and symbols, password expiry, prevent reuse, and whether users can change their own password.

### MFA (multi-factor authentication)
Something you **know** (password) + something you **have** (a device).

| MFA type | Example |
|---|---|
| **Passkey / FIDO2 security key** | YubiKey, phone or laptop passkey (phishing-resistant) |
| **Virtual authenticator app** | Google Authenticator, Microsoft Authenticator, Authy |
| **Hardware TOTP token** | A small key-fob that shows a code |

- You can register **up to 8 MFA devices** per root or IAM user.
- Use the condition key `aws:MultiFactorAuthPresent` to require MFA for sensitive actions.

> **Analogy:** The vault needs your keycard **and** your fingerprint. A stolen card alone is useless.

### Access key hygiene
- Prefer **roles** (temporary credentials) over access keys.
- If you must use keys: never commit them to Git, rotate regularly, delete unused ones.
- On your laptop, use `aws configure sso` (Identity Center) instead of long-term keys.

---

## Part 5: IAM security tools (the audit office)

| Tool | Level | What it shows | Analogy |
|---|---|---|---|
| **IAM Credentials Report** | Account | CSV of every user: password age, MFA on/off, access key age and last use | The yearly list of every ID card issued |
| **Last accessed (Access Advisor)** | User / group / role / policy | Which services the identity actually used, and when | Door-swipe history per keycard |
| **IAM Access Analyzer** | Account / Organization | **External access** (resources shared outside your zone of trust), **unused access**, policy validation, and **policy generation** from CloudTrail activity | An inspector who flags doors left open to strangers |
| **Policy Simulator** | Policy | Tests whether policies would allow an action | A dry run before printing the keycard |

Use **Last accessed** + **Access Analyzer** to trim permissions toward **least privilege**.

---

## Part 6: IAM Identity Center (single sign-on)
- The **recommended** way for people to sign in to **many AWS accounts** with **one login**.
- Users come from its own directory or an external identity provider (Microsoft Entra ID, Okta, Google Workspace...).
- You assign **permission sets** per account; Identity Center creates the roles behind the scenes. Users get **temporary** credentials.

> **Analogy:** One city-wide smart card that opens the right doors in every district, instead of carrying a separate card for each building.

---

## Best practices checklist
1. Lock the root user: **MFA**, no access keys, use only for root-only tasks.
2. One person = one identity. **Never share** credentials.
3. Give permissions through **groups** (or Identity Center permission sets), not one user at a time.
4. **Least privilege**: start small, add only what is needed.
5. Use **roles** for applications and AWS services. **No keys in code.**
6. Enforce a strong **password policy** and **MFA** for everyone.
7. Review regularly with **Credentials Report**, **Last accessed** and **Access Analyzer**.

> **Memory hook: "Lock, Label, Limit, Lend, Look"** → **Lock** root · **Label** one ID per person · **Limit** to least privilege · **Lend** roles instead of keys · **Look** at the reports.

---

## Quick comparison

| | User | Group | Role |
|---|---|---|---|
| An identity you can act as? | Yes | No | Yes (by assuming it) |
| Long-term credentials? | Yes (password, keys) | No | **No** (temporary, via STS) |
| Typical holder | A person | A team of users | An app, an AWS service, another account, a federated user |
| City analogy | Personal ID card | Department | Visitor badge that expires |

---

## Exam tips (SAA-C03)
- **"Application on EC2 needs to access S3 / DynamoDB"** → **IAM role** via **instance profile**. Never store access keys on the instance.
- **"Lambda needs to write to DynamoDB"** → Lambda **execution role**.
- **"Users in account B need access to resources in account A"** → **cross-account role** (trust policy names account B), or a **resource-based policy** where the service supports it.
- **"Employees already have corporate (Active Directory / SAML) logins"** → **IAM Identity Center** or **SAML 2.0 federation**. Do not create an IAM user per employee.
- **"Mobile / web app users need temporary AWS access"** → **Amazon Cognito** (web identity federation).
- **"Explicit Deny"** always wins over any Allow.
- **"Let developers create roles without escalating privileges"** → **permission boundaries**.
- **"Audit which users have MFA / old access keys"** → **IAM Credentials Report**.
- **"Remove permissions not used in 90 days"** → **Last accessed** or **Access Analyzer unused access**.
- **"Find S3 buckets or KMS keys shared with external accounts"** → **IAM Access Analyzer**.
- **"Require MFA before deleting / stopping"** → policy `Condition` with `aws:MultiFactorAuthPresent`.
- **"Least privilege"** → customer managed policy scoped to specific actions and ARNs.

## Common traps
- **Groups cannot contain groups**, and a group cannot be a `Principal`.
- New users have **no permissions** by default (implicit deny).
- IAM is **global**. You do not create users "in a Region".
- A role needs **both** a trust policy and a permissions policy. Wrong trust policy = nobody can assume it.
- A permission boundary **never grants** anything on its own.
- `AdministratorAccess` does **not** let an IAM user do root-only tasks (like closing the account).
- Access keys on EC2 "work", but they are always the **wrong answer** when a role is an option.
- An identity-based policy with a `Principal` element is invalid. `Principal` belongs in resource-based and trust policies.

## Recall check
- [ ] Can I explain user, group, role and policy with the badge-office analogy, in 2 minutes?
- [ ] What two policies does every role have, and what question does each answer?
- [ ] Can I name the 5 parts of a policy statement? (PEARC)
- [ ] What are the steps of policy evaluation? What always wins?
- [ ] What is a permission boundary, and what does it **not** do?
- [ ] Identity-based vs resource-based policy: one example of each.
- [ ] Which tool for: MFA audit of all users? Unused permissions? Resources shared externally?
- [ ] Why is Identity Center preferred over IAM users for people?

## Practice this section
Hands-on labs, sample policies, scripts and a quiz: [Day 2 practice pack](README.md)

## My notes
_Add your own notes here._
