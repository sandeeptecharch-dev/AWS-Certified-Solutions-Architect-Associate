# LinkedIn post: 2.4 Route tables

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the Route tables lesson.

Image to attach: `linkedin-image.svg` (open in a browser, export as 1200×1200 PNG; a PNG export is included).

---

```text
Monday, 11:40 AM. Orders stuck on "pending". 😰
The payments service couldn't reach the payment provider.

The cause? One subnet that nobody linked to a route table.

🧠 Route tables are the road signs inside your VPC.
Each sign says: "to go HERE, take THAT gate."

🔍 What every engineer should know:

🪧 Route = destination → target
0.0.0.0/0 → igw (Internet Gateway) or nat (NAT gateway)

🏠 Every route table has a "local" route
10.0.0.0/16 → local. That's why all subnets can talk. You can't delete it.

🔗 One subnet uses exactly ONE route table
Forget to link it, and it silently uses the MAIN route table.

🎯 Longest prefix match wins
A /16 route beats 0.0.0.0/0. The most specific route always wins.

🆓 S3 gateway endpoint = free route to S3
Skips the NAT gateway and its per-GB bill.

🏭 How ShopFast (our 10M-user e-commerce app) does it:
• rt-public: local + 0.0.0.0/0 → IGW (load balancers)
• rt-app-a/b/c: local + 0.0.0.0/0 → NAT in the SAME AZ (containers)
• rt-data: local only (Aurora, no internet)
• Main route table: local only. Nobody uses it.

One ECS task, three trips:
Aurora → local. Payment API → NAT. Invoice to S3 → free endpoint.

⚠️ Mistake to avoid:
Adding an Internet Gateway route to the MAIN route table "to make things work".
Now every forgotten subnet is public. Including the one where someone puts a database.

💬 Have you ever been bitten by a missing route table association? 👇

#AWS #DevOps #CloudComputing #AWSNetworking #VPC #RouteTables #Terraform #LearningInPublic
```

---

**Character count:** 1500 / 2000 (including spaces, emojis and hashtags; counted as Unicode characters).
