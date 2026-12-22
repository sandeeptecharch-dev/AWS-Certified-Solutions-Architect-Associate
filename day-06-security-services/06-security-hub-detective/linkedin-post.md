# LinkedIn post: 11.6 Security Hub & Detective

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the Security Hub and Detective lesson.

Image to attach: `linkedin-image.png` (1200×1200, exported from `linkedin-image.svg`, which opens in any browser).

---

```text
Saturday, 1:40 AM. One server. Four security alerts. Four different consoles. 😬

Three teams each saw one alert and planned it for Monday.
Nobody saw that all four were about the same server.

🧠 Think of a housing society:
The CCTV guard, the lock inspector and the building inspector all write complaints.
Security Hub = one complaint board, sorted by flat.
Detective = the detective with a year of gate registers.

🔍 Who does what on AWS:

📹 GuardDuty: "someone is attacking"
🔓 Inspector: "this software is weak"
📐 AWS Config: "this breaks our rules"
📋 Security Hub: "fix this one first"
🕵️ Detective: "here is what really happened"

🏭 The same night at ShopFast (our 10M-user example store), done right:
Security Hub shows 4 findings on the image-resizer server: stolen role credentials, an exploitable library, IMDSv1 (the old, weaker way a server gets its credentials) and an open port.
Detective checks the role: a known bad IP, a new location, buckets listed, 9 failed attempts to create a user.
On-call revokes the role's sessions and isolates the server. Then they investigate, with the evidence still there.

💡 New this month: the core Security Hub plan has no extra charge. You pay for the services that create the findings.

⚠️ Mistake to avoid:
Turning on Detective after the incident. It can't see the past, and it needs about 2 weeks to learn what is normal.
Watch the cost too: in Mumbai it is $2.50 per GB of logs after a 30-day trial.

💬 If you got 4 alerts tonight, would you know they are about the same server? 👇

#AWS #CloudSecurity #SecurityHub #AmazonDetective #DevSecOps #IncidentResponse #DevOps #LearningInPublic
```

---

**Character count:** 1651 / 2000 (including spaces, emojis and hashtags).
