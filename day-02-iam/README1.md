# Day 2: IAM (Identity and Access Management)

> **Learn AWS with me · Day 02 / 25 · SAA-C03**
>
> **City analogy:** IAM is the city's **ID and badge office**. Today you put the **master key** (root) back in the safe, print yourself a **named ID card** (IAM user) in the **Admins department** (group), learn to read the **rulebook** (policies), and pick up a **visitor badge that expires** (role).

This folder works like a handout. Read it from top to bottom: first the 5-minute explanation below, then follow the **reading path**.

---

## Reading path

| Step | Open | What you get | Time |
|---|---|---|---|
| 1 | [Theory notes: sections/02-iam.md](../../sections/02-iam.md) | The full chapter: users, groups, roles, policies, evaluation, tools, exam tips, traps | 30 min |
| 2 | [Lab 1: Open the badge office](lab-01-admin-user-and-mfa.md) | Password policy, `Admins` group, your admin user with MFA, see implicit deny | 25 min |
| 3 | [Lab 2: Read and test the rulebook](lab-02-policies-and-simulator.md) | Least privilege, explicit deny, permission boundary, MFA condition in the Policy Simulator | 25 min |
| 4 | [Lab 3: Wear a visitor badge and audit](lab-03-roles-and-audit.md) | Create and assume a role (CLI, boto3, console), then Credentials Report, Last accessed, Access Analyzer | 30 min |
| 5 | [Sample policies guide](policies/README.md) | 11 real policy files: identity, resource-based, trust, boundary, MFA condition | 10 min |
| 6 | [Quiz](quiz.md) | 12 exam-style questions with answers. Target 10/12 | 15 min |

---

## IAM in 5 minutes

### The badge office: 4 building blocks

| IAM | City analogy | Remember |
|---|---|---|
| **User** | Personal **ID card** | One person, one card. Password (console) or access keys (CLI). Starts with **zero** access |
| **Group** | **Department** | Rules for the whole team. Holds users only, **no groups inside groups** |
| **Role** | **Visitor badge that expires** | No password, no long-term keys. **Trust policy** = guest list, **permissions policy** = floors it opens. For EC2, Lambda, other accounts |
| **Policy** | **Rulebook** | JSON that says which doors open. On identities or on resources |

**Root user** = the **master key** to city hall. MFA on, no access keys, only for root-only tasks.

IAM is **global** (works in every Region) and **free**.

### Read the rulebook: PEARC

```json
{
  "Effect": "Allow",
  "Action": "s3:GetObject",
  "Resource": "arn:aws:s3:::city-library/*",
  "Condition": { "Bool": { "aws:MultiFactorAuthPresent": "true" } }
}
```

| Letter | Element | Meaning |
|---|---|---|
| **P** | Principal | **Who**. Only in resource-based and trust policies |
| **E** | Effect | Allow or Deny |
| **A** | Action | Which doors (API calls) |
| **R** | Resource | Which building (ARN) |
| **C** | Condition | Only if MFA, IP, time, tags... |

### How AWS decides: "Deny beats Allow, Allow beats silence"

```
Request arrives
   │
   ▼
1. Start: every door shut ............ implicit deny
   │
   ▼
2. Any explicit Deny? ── yes ──► DENIED (nothing can override)
   │ no
   ▼
3. Any Allow? ────────── yes ──► ALLOWED (if no boundary / SCP blocks it)
   │ no
   ▼
   DENIED (implicit)
```

**Permission boundary** = a card printed **"floors 1 to 3 only"**. It caps what a user or role can ever get. Effective permissions = identity policy **∩** boundary. It **never grants** on its own.

### Best practices: Lock, Label, Limit, Lend, Look

| | Do this |
|---|---|
| 🔒 **Lock** | Root user with MFA, no root access keys |
| 🏷️ **Label** | One identity per person, never share |
| 📏 **Limit** | Least privilege, permissions through groups |
| 🤝 **Lend** | Roles (temporary credentials), not access keys |
| 🔍 **Look** | Credentials Report, Last accessed, Access Analyzer |

### Exam cues

| The question says... | Pick |
|---|---|
| App on EC2 needs S3 | **IAM role** (instance profile), never keys |
| Employees already have corporate logins | **IAM Identity Center** |
| Access from another AWS account | **Cross-account role** or resource-based policy |
| Developers create roles without escalating | **Permission boundary** |
| Which users have no MFA / old keys? | **Credentials Report** |
| Resources shared outside my account | **IAM Access Analyzer** |

---

## What you will be able to do by the end
- Explain users, groups, roles and policies in one line each, using the badge-office analogy
- Stop using root: create an admin user in a group, with MFA and a password policy
- Read any policy JSON using **PEARC**
- Predict **allowed / implicit deny / explicit deny** and prove it with the Policy Simulator
- Explain a **permission boundary** and show that it never grants on its own
- Create a role, assume it, and see temporary `ASIA...` credentials
- Audit an account with the Credentials Report, Last accessed and Access Analyzer

## Folder map

```
day-02-iam/
├── README.md                          ← you are here (start)
├── lab-01-admin-user-and-mfa.md       ← step 2
├── lab-02-policies-and-simulator.md   ← step 3
├── lab-03-roles-and-audit.md          ← step 4
├── policies/                          ← step 5: 11 sample policies + guide
│   └── README.md
├── scripts/                           ← used inside the labs
│   ├── whoami.sh                Are you root, a user, or wearing a role?
│   ├── simulate-policy.sh       Dry-run any policy (optional boundary)
│   ├── create-demo-role.sh      Create CityVisitorRole for Lab 3
│   ├── assume_role_demo.py      boto3: assume the role, try 3 doors
│   ├── iam_audit.py             Credentials Report audit
│   └── cleanup.sh               Delete the lab role
└── quiz.md                            ← step 6
```

**Cost:** everything here is free. IAM has no charge, the simulator creates nothing, and the one role the labs create is deleted by `scripts/cleanup.sh`. Skip the paid **unused access** analyzer.

**You need:** an AWS account with root MFA on, and a browser with **AWS CloudShell** (CLI, Python and boto3 pre-installed). For Labs 2 and 3, sign in as the **admin user from Lab 1**, not root (root cannot assume roles).

## Day 2 checklist
- [ ] Read the theory notes and ticked the recall check
- [ ] Password policy set
- [ ] Admin user created in the `Admins` group, with MFA, and I signed in with it
- [ ] Saw implicit deny with a brand-new user
- [ ] Simulated allowed, implicitDeny and explicitDeny results
- [ ] Showed a permission boundary blocking admin rights
- [ ] Assumed `CityVisitorRole` and saw an `ASIA...` key with an expiry
- [ ] Ran `iam_audit.py` with zero findings
- [ ] Ran `cleanup.sh`
- [ ] Scored 10/12 or more on the quiz

---

**Start here →** [Step 1: Theory notes](../../sections/02-iam.md)
