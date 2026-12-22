# LinkedIn post: 11.3 AWS WAF & AWS Shield

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the WAF and Shield lesson.

Image to attach: `linkedin-image.png` (1200×1200, exported from `linkedin-image.svg`, which opens in any browser).

---

```text
Diwali sale, 8:04 PM. Bots tried 40,000 stolen passwords on our login page. Checkout went down for 23 minutes.
The security group did its job perfectly. It let every request in. 😬

Why? A security group reads the envelope (IP and port).
AWS WAF reads the letter inside.

🧠 Think of a housing society's main gate:
AWS Shield = the traffic police. They stop 10,000 fake vehicles from jamming the road.
AWS WAF = the gate officer with a rulebook. Every visitor's form gets checked.

🔍 What to know:
🚓 Shield Standard is free and always on. It handles common network floods (SYN, UDP).
👮 WAF stops SQL injection, bad bots and login floods on CloudFront, ALB and API Gateway.
⏱️ A rate-based rule blocks an IP that sends too many requests.
👀 Start every rule in Count mode. Read the logs. Then Block.
💰 Shield Advanced is $3,000 a month with a 1-year commitment. Never subscribe just to test it.

🏭 How ShopFast (10M users) fixed it:
WAF on CloudFront stopped the bots. One hour later the site fell again.
The attackers had found the load balancer's own address and skipped CloudFront.
The real fix: the ALB now accepts traffic only from our CloudFront. Back door closed.

⚠️ Mistake to avoid:
Switching on the core rule set in Block mode on a Friday.
It blocks request bodies over 8 KB, so 14,200 customer photo uploads failed before Monday.

📅 WAF pricing changes on 1 February 2027: you pay per protected resource, and rules are included. Many small load balancers? Check your bill now.

💬 Can someone reach your load balancer without going through CloudFront? Have you tested it? 👇

#AWS #DevOps #CloudSecurity #AWSWAF #DDoS #CloudFront #SolutionsArchitect #LearningInPublic
```

---

**Character count:** 1673 / 2000 (including spaces, emojis and hashtags; counted as Unicode characters).
