# LinkedIn post: 2.6 NAT Gateway

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the NAT Gateway lesson.

Image to attach: `linkedin-image.svg` (open in a browser, export as 1200×1200 PNG; a PNG export is included).

---

```text
38% of payments failed during a sale.
Every checkout container was healthy. 🤯

The cause? ONE NAT gateway, in ONE Availability Zone.
When that AZ struggled, checkout in the other two AZs lost the internet too.

🧠 A NAT gateway is the courier desk of a gated society.
Residents send parcels out with the desk's return address. Replies come back. Strangers can't walk in.

🔍 What every engineer should know:

🔒 Outbound-only for IPv4
Private servers call out. The internet can never call in.

🏢 The NAT lives in a PUBLIC subnet
Private route table: 0.0.0.0/0 → NAT
NAT's subnet: 0.0.0.0/0 → Internet Gateway

📍 It is zonal
1 NAT = 1 AZ. For HA, run one NAT per AZ, and point each AZ's route table to its own NAT.

🌍 NEW: Regional NAT gateway (Nov 2025)
One NAT for the whole VPC. No public subnet. Auto-expands to AZs with workloads (can take up to 60 min).

🧱 It is not a firewall
No security group on a NAT. Security groups and NACLs still control egress.

💰 It is not free
~$0.056/hour + ~$0.056 per GB in Mumbai. Deleting the NAT does NOT release its Elastic IP.

🏭 How ShopFast (our 10M-user e-commerce app) uses it:
Checkout tasks call the payment API, order workers book couriers, servers patch.
3 NATs, one per AZ. The payment partner allow-lists their 3 Elastic IPs.
S3 and DynamoDB traffic skips the NAT via free gateway endpoints: the bill went from $4,100 to $900.

⚠️ Mistake to avoid:
One shared private route table pointing every AZ to a single NAT.
It's a hidden single point of failure AND you pay cross-AZ charges.

💬 One NAT per AZ, or the new regional NAT: which would you pick for production? 👇

#AWS #DevOps #CloudComputing #AWSNetworking #VPC #NATGateway #SolutionsArchitect #LearningInPublic
```

---

**Character count:** 1713 / 2000 (including spaces, emojis and hashtags; counted as Unicode characters).
