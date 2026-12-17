# LinkedIn post: 2.3 Subnets

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the Subnets lesson.

Image to attach: `linkedin-image.svg` (open in a browser, export as 1200×1200 PNG; a PNG export is included).

---

```text
Diwali sale. 8 PM. Traffic jumps 6x. 🪔
ECS tries to start 300 more checkout containers… and fails: "insufficient free addresses in subnet".

The culprit? A subnet that was too small.

🧠 Think of a VPC as a gated housing society.
Subnets are the buildings. Each building has a fixed number of flats (IP addresses).

🔍 What every engineer should know:

🏢 Subnet = a slice of your VPC's IP range
e.g. VPC 10.0.0.0/16 → app subnet 10.0.16.0/20

📍 One subnet = ONE Availability Zone
Need high availability? One subnet per tier, per AZ.

🔢 AWS keeps 5 IPs in every subnet
A /24 gives you 251, not 256. A /20 gives 4,091.

🐳 Containers eat IPs
Every Fargate task or EKS pod gets its own IP. Size app subnets at /20 or bigger.

🚦 "Public" is not a checkbox
A subnet is public only if its route table sends 0.0.0.0/0 to an Internet Gateway.

💰 Subnets are free. Public IPv4 addresses are not ($0.005/hour each). Keep auto-assign public IP off.

🏭 How ShopFast (our 10M-user e-commerce app) does it:
3 AZs × 3 tiers = 9 subnets in Mumbai
• Public /24: load balancer, NAT
• App /20: ECS checkout tasks
• Data /24: Aurora + ElastiCache, no internet at all
One checkout = ALB (10.0.0.25) → ECS task (10.0.33.140) → Aurora (10.0.64.10).

⚠️ Mistake to avoid:
You can't resize a subnet later.
Plan big app subnets on day one, and keep spare space in the VPC for new ones.

💬 What size do you use for your app subnets: /24, /20, or bigger? 👇

#AWS #DevOps #CloudComputing #AWSNetworking #VPC #Subnets #SolutionsArchitect #LearningInPublic
```

---

**Character count:** 1522 / 2000 (including spaces, emojis and hashtags; counted as Unicode characters).
