# LinkedIn post: 2.2 VPC Foundations

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the VPC lesson.

Image to attach: `linkedin-image.svg` (open in a browser, export as 1200×1200 PNG; a PNG export is included).  Alternative: `image-prompt.md` for AI image tools.

---

```text
One NAT gateway took down every payment on Black Friday. 😱
And it wasn't even broken. Its AZ was.

Let's talk about the thing every AWS app lives inside: the VPC.

🧠 Think of a VPC as a gated housing society.
Subnets are the buildings. Route tables are the road signs. The Internet Gateway is the main gate.

🔍 What you need to know:

🏘️ VPC = your private network in one Region
Pick a CIDR like 10.0.0.0/16 (65,536 IPs). Plan it once. Overlapping CIDRs can't be peered later.

🏢 Subnet = a slice of that range, in ONE Availability Zone
AWS keeps 5 IPs in every subnet. A /24 gives you 251, not 256.

🚦 Public vs private is decided by ONE route
0.0.0.0/0 → Internet Gateway = public. No such route = private. No checkbox.

📦 NAT gateway = a courier desk
Private servers can call out (payment APIs, patches). Nobody can call in.

🔐 Databases get no internet route at all. Not even through NAT.

💰 NAT costs ~$0.056/hour + per GB in Mumbai. Free S3 gateway endpoints keep S3 traffic off NAT.

🏭 How ShopFast (our 10M-user e-commerce app) runs it:
3 AZs × 3 tiers:
• Public: load balancer + NAT
• App: ECS containers in /20 subnets (every task needs its own IP)
• Data: Aurora + ElastiCache, local routes only
Each AZ's app subnet routes to the NAT in its OWN AZ.

⚠️ Mistake to avoid:
One NAT gateway for all three AZs "to save money".
When that AZ has a bad day, the other two lose the internet too. That's the Black Friday story above.
Fix: one NAT per AZ, or the new regional NAT gateway.

💬 How do you plan CIDRs across many VPCs? Spreadsheet, IPAM, or "we'll fix it later"? 👇

#AWS #DevOps #CloudComputing #AWSNetworking #VPC #Terraform #SolutionsArchitect #LearningInPublic
```

---

**Character count:** 1677 / 2000 (including spaces, emojis and hashtags; counted as Unicode characters).
