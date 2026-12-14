# Day 2: IAM (Identity and Access Management)

> **City analogy:** IAM is the city's **ID and badge office**. Today you put the **master key** (root) back in the safe, print yourself a **named ID card** (IAM user) in the **Admins department** (group), learn to read the **rulebook** (policies), and pick up a **visitor badge that expires** (role).

**Theory notes:** [notes.md](notes.md)

## What you will be able to do by the end
- Explain users, groups, roles and policies in one line each, using the badge-office analogy
- Stop using root: create an admin user in a group, with MFA and a password policy
- Read any policy JSON using **PEARC** (Principal, Effect, Action, Resource, Condition)
- Predict **allowed / implicit deny / explicit deny** and prove it with the Policy Simulator
- Explain a **permission boundary** and show that it never grants on its own
- Create a role, assume it, and see temporary `ASIA...` credentials expire
- Audit an account with the Credentials Report, Last accessed and Access Analyzer

## Practice files

| # | File | What you do | Time |
|---|---|---|---|
| 1 | [lab-01-admin-user-and-mfa.md](lab-01-admin-user-and-mfa.md) | Password policy, `Admins` group, your admin user with MFA, prove implicit deny | 25 min |
| 2 | [lab-02-policies-and-simulator.md](lab-02-policies-and-simulator.md) | Read policies, test least privilege, explicit deny, boundaries and MFA conditions in the simulator | 25 min |
| 3 | [lab-03-roles-and-audit.md](lab-03-roles-and-audit.md) | Create and assume a role (CLI, boto3, console), then audit the account | 30 min |
| 4 | [policies/](policies/README.md) | 11 sample policies: identity, resource-based, trust, boundary, MFA condition | read |
| 5 | [scripts/whoami.sh](scripts/whoami.sh) | Are you root, an IAM user, or wearing a role? | 1 min |
| 6 | [scripts/simulate-policy.sh](scripts/simulate-policy.sh) | Dry-run any policy (with optional boundary) against a list of actions | 5 min |
| 7 | [scripts/create-demo-role.sh](scripts/create-demo-role.sh) | Create `CityVisitorRole` (trust + ReadOnlyAccess + one explicit Deny) | 2 min |
| 8 | [scripts/assume_role_demo.py](scripts/assume_role_demo.py) | boto3: assume the role and try three doors (allow, explicit deny, implicit deny) | 3 min |
| 9 | [scripts/iam_audit.py](scripts/iam_audit.py) | Credentials Report audit: no MFA, root keys, old or unused access keys | 2 min |
| 10 | [scripts/cleanup.sh](scripts/cleanup.sh) | Delete the lab role | 1 min |
| 11 | [quiz.md](quiz.md) | 12 exam-style questions with answers | 15 min |

**Cost:** everything here is free. IAM has no charge, the simulator creates nothing, and the only resource created (a role) is deleted by `cleanup.sh`. Skip the paid **unused access** analyzer.

## What you need
- An AWS account with root MFA on
- A browser with **AWS CloudShell** (CLI, Python and boto3 are pre-installed)
- For Labs 2 and 3: sign in as the **admin user from Lab 1**, not root (root cannot assume roles)

## Save your work with Git

```bash
git add days/day-02-iam sections/02-iam.md
git commit -m "Day 2: IAM - labs, policies, scripts, quiz"
git push
```

Do **not** commit `credentials-report.csv` or any access keys. Add this to `.gitignore`:

```
credentials-report.csv
*.pem
.aws/
```

## Day 2 checklist
- [ ] Password policy set
- [ ] Admin user created in the `Admins` group, with MFA, and I signed in with it
- [ ] Saw implicit deny with a brand-new user
- [ ] Simulated allowed, implicitDeny and explicitDeny results
- [ ] Showed a permission boundary blocking admin rights
- [ ] Assumed `CityVisitorRole` and saw an `ASIA...` key with an expiry
- [ ] Ran `iam_audit.py` with zero findings
- [ ] Ran `cleanup.sh`
- [ ] Scored 10/12 or more on the quiz
