Day 2 of "Learn AWS with me" 🏙️
IAM (Identity and Access Management)

Imagine AWS as a city. Every city needs a badge office that decides who gets in and which doors they can open. In AWS, that office is IAM. It is global and it is free.

🪪 User = a personal ID card
One person, one card. Password for the console, access keys for the CLI. A new card opens zero doors until a rule says so.

🏢 Group = a department
Put the rules on the department, not on each person. Join Finance, your card opens the vault floor. Groups hold users only, never other groups.

🎫 Role = a visitor badge that expires
No password, no long-term keys. The front desk checks the guest list (trust policy), prints a badge (permissions policy) and it stops working after a set time (temporary STS credentials). This is how EC2, Lambda and other accounts get access.

📜 Policy = the rulebook
JSON with 5 parts. Remember PEARC:
Principal · Effect · Action · Resource · Condition

⚖️ How AWS decides
Deny beats Allow. Allow beats silence.
1. Everything starts denied
2. Any explicit Deny? Door stays shut
3. Any Allow? Door opens
One "keep shut" sign on the door beats every "allow" stamp on your card.

🚧 Permission boundary = a card printed "floors 1 to 3 only"
Even if someone stamps "all floors", it stops at 3. It limits, it never grants.

🔐 Lock, Label, Limit, Lend, Look
Lock the root user with MFA · Label one ID per person · Limit to least privilege · Lend roles instead of keys · Look at the Credentials Report and Access Analyzer

Exam cues 🎯
"App on EC2 needs S3" → IAM role (instance profile), never keys
"Access from another AWS account" → cross-account role
"Employees already have corporate logins" → IAM Identity Center
"Developers create roles without escalating" → permission boundary
"Which users have no MFA?" → Credentials Report
"Resources shared outside my account" → IAM Access Analyzer

🛠️ Try it today (free, nothing is created, in AWS CloudShell):
aws iam get-account-summary --query "SummaryMap.[AccountMFAEnabled,AccountAccessKeysPresent]"
You want 1 for root MFA and 0 for root access keys.

My full practice pack for today (3 labs, 11 sample policies, CLI and boto3 scripts, a policy simulator walkthrough and a 12-question quiz) is ready. Comment "DAY2" and I'll share it.

What was the first IAM mistake you made? Tell me in the comments 👇

#AWS #AWSCertified #SAAC03 #SolutionsArchitect #CloudComputing #CloudSecurity #IAM #LearnAWSWithMe #CloudLearning
