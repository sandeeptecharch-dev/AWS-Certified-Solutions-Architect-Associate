# LinkedIn post: 11.5 Amazon Inspector & Amazon GuardDuty

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the Inspector and GuardDuty lesson.

Image to attach: `linkedin-image.png` (1200×1200, exported from `linkedin-image.svg`, which opens in any browser).

---

```text
3:07 AM. One of our servers started mining Bitcoin.
The sad part? We had been warned 20 days earlier. 😬

Two AWS services. Two different questions.

🧠 Think of a gated housing society:
Amazon Inspector = the lock auditor. "Flat 302 has a faulty lock. Replace it."
Amazon GuardDuty = the night watchman. "Someone is in flat 302 right now."

🔍 In simple words:
🔐 Inspector finds known holes (CVEs) in EC2 servers, container images and Lambda functions
🔁 When a new hole is published, it checks your software again by itself
👀 GuardDuty reads CloudTrail, network and DNS logs. You don't have to turn them on
🚨 It spots crypto mining, stolen credentials and strange API calls
✋ Neither one blocks or patches. They tell you. You act

🏭 How it played out at ShopFast (our example app with 10M users):
Inspector had flagged Log4j 2.14.1 on the server: critical, exploit known, fix available. It got lost in a long list.
Then GuardDuty raised a High finding. EventBridge started a Lambda function that moved the server into a security group with no rules and took a disk snapshot.
But the attacker already had the server's IAM credentials. The on-call engineer revoked those sessions too.

⚠️ Mistake to avoid:
Fixing findings by severity alone. A Critical in an image nobody runs can wait. A High on a live service with a public exploit can't.
Ask 3 questions: Is there an exploit? Is there a fix? Is it running?

💰 Both have free trials: 15 days for Inspector, 30 for GuardDuty. Check the usage page before they end.

💬 Who owns the vulnerability list in your team: security, DevOps, or nobody? 👇

#AWS #DevOps #CloudSecurity #GuardDuty #AmazonInspector #DevSecOps #LearningInPublic
```

---

**Character count:** 1687 / 2000 (including spaces, emojis and hashtags; emojis counted the long way, as 2 characters).
