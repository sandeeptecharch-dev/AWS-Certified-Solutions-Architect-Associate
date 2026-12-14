# Day 2 Quiz: IAM

12 exam-style questions. Answer first, then open the box to check. Target: **10/12**.

---

**1.** An application on an EC2 instance needs to read objects from an S3 bucket. What is the most secure way to give it access?

A. Create an IAM user and store its access keys on the instance · B. Attach an IAM role to the instance (instance profile) · C. Make the bucket public · D. Use the root user's keys

<details><summary>Answer</summary>

**B.** A role gives the app **temporary, auto-rotating** credentials. No keys to leak. Keys on an instance are always the wrong answer when a role is possible.
</details>

---

**2.** Which statement about IAM groups is **true**?

A. Groups can contain other groups · B. A group can be the `Principal` in a bucket policy · C. A user can belong to multiple groups · D. Groups have their own access keys

<details><summary>Answer</summary>

**C.** A user can be in up to 10 groups. Groups cannot be nested, cannot be a principal and have no credentials.
</details>

---

**3.** A user is in a group with `AmazonS3FullAccess`. An inline policy on the user has `"Effect": "Deny"` for `s3:DeleteBucket`. Can the user delete a bucket?

<details><summary>Answer</summary>

**No.** An **explicit Deny** always wins, no matter how many Allows exist.
</details>

---

**4.** A new IAM user has been created with no policies attached and is in no groups. What can they do?

A. Read-only access to everything · B. Full access in their home Region · C. Nothing (implicit deny), apart from a few self-service actions if a policy allows them · D. Everything except billing

<details><summary>Answer</summary>

**C.** Everything starts as **implicit deny**. Permissions must be granted.
</details>

---

**5.** A company with 500 employees already uses Microsoft Entra ID (Azure AD) for logins. They want employees to access several AWS accounts without new passwords. What should they use?

A. Create 500 IAM users · B. IAM Identity Center connected to Entra ID · C. Share one IAM user per team · D. Amazon Cognito user pools

<details><summary>Answer</summary>

**B. IAM Identity Center** (SAML/SCIM federation). One login, permission sets per account, temporary credentials. Cognito is for **app end-users**, not workforce.
</details>

---

**6.** Developers must be able to create IAM roles for their Lambda functions, but must not be able to create a role with more permissions than they have. What should you use?

A. SCP · B. Permission boundary · C. Access Analyzer · D. Inline policy

<details><summary>Answer</summary>

**B. Permission boundary.** Require that every role they create has the boundary attached. Effective permissions = identity policy ∩ boundary.
</details>

---

**7.** Every IAM role has two kinds of policy. What are they?

<details><summary>Answer</summary>

A **trust policy** (who may assume the role) and a **permissions policy** (what the role can do once assumed).
</details>

---

**8.** The security team wants a list of all IAM users showing whether MFA is enabled and when each access key was last rotated. Which feature gives this?

A. IAM Access Analyzer · B. IAM Credentials Report · C. CloudWatch Logs · D. Last accessed

<details><summary>Answer</summary>

**B. Credentials Report** (account-level CSV). **Last accessed** shows which **services** an identity used, not MFA or key age.
</details>

---

**9.** You need to find S3 buckets, KMS keys and IAM roles in your account that can be accessed from **outside** your organization. Which service?

A. IAM Access Analyzer · B. Trusted Advisor · C. Policy Simulator · D. Credentials Report

<details><summary>Answer</summary>

**A. IAM Access Analyzer** (external access findings). It reports resources shared outside your **zone of trust**.
</details>

---

**10.** Which policy element appears in an S3 bucket policy but **not** in an identity-based policy attached to a user?

A. `Effect` · B. `Action` · C. `Principal` · D. `Resource`

<details><summary>Answer</summary>

**C. `Principal`.** Resource-based and trust policies must say **who**. An identity-based policy is already attached to the "who".
</details>

---

**11.** A user's identity policy allows `ec2:*`. Their permission boundary allows only `s3:*`. Can they launch an EC2 instance?

<details><summary>Answer</summary>

**No.** Only actions allowed by **both** the identity policy and the boundary are allowed. Here the overlap is empty, so they can do neither EC2 nor S3. A boundary never grants on its own.
</details>

---

**12.** Which **two** are AWS best practices for the root user? (Choose two.)

A. Enable MFA · B. Create access keys for automation · C. Use it for daily admin work · D. Use it only for tasks that require root · E. Share it with the admin team

<details><summary>Answer</summary>

**A and D.** Root has MFA, no access keys, and is used only for root-only tasks (such as closing the account or changing the support plan).
</details>

---

### Score
- **11-12:** Ready for the next section
- **8-10:** Re-read the Exam tips and Common traps in the [notes](notes.md)
- **Below 8:** Redo Lab 2 (the simulator) and read the notes again
