# LinkedIn post: 11.2 Governance & Operations (Systems Manager, CloudTrail, AWS Config)

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the Systems Manager, CloudTrail and AWS Config lesson.

Image to attach: `linkedin-image.png` (1200×1200, exported from `linkedin-image.svg`, which opens in any browser).

---

```text
Saturday, 2:13 AM. Someone opened port 22 to the whole internet on our payments security group.
3 minutes later it was closed again. Nobody woke up. 😴

That's 3 AWS services working as one team.

🧠 Think of a housing society's control room:
Systems Manager = the estate office with an intercom to every flat. Nobody gets master keys.
CloudTrail = the gate register + CCTV. Who came, when, from where.
AWS Config = the building inspector with a photo album of every flat and the rulebook.

🔍 What each one does:

🛠️ Systems Manager
Shell into servers with Session Manager: no SSH keys, no bastion, zero inbound rules.
Patch 380 servers every Sunday, 25% at a time.
Settings in Parameter Store, by path.

📒 CloudTrail
Records every API call: who, what, when, from which IP.
90 days of history free. A multi-Region trail keeps years in S3.
Log file validation proves nobody edited the logs.

📸 AWS Config
Records each resource's configuration after every change.
Rules mark it COMPLIANT or NON_COMPLIANT.
Remediation runs an SSM Automation runbook to fix it.

🏭 How ShopFast (10M users) used them that night:
Config's restricted-ssh rule flagged the security group in ~3 minutes, and a runbook removed the rule.
CloudTrail named the user: a contractor, console login without MFA, from an unknown IP.
It also showed 2 blocked attempts to stop CloudTrail and Config (an SCP said no).

⚠️ Mistake to avoid:
Recording every resource type continuously in Config.
When Fargate scaled 10x for Diwali, each task's network interface became a config item. The bill went from $310 to $4,900.
Exclude noisy types or record them daily.

💬 Is port 22 still open anywhere in your AWS accounts? Be honest 👇

#AWS #DevOps #CloudSecurity #CloudTrail #AWSConfig #SystemsManager #SolutionsArchitect #LearningInPublic
```

---

**Character count:** 1793 / 2000 (including spaces, emojis and hashtags; counted as Unicode characters).
