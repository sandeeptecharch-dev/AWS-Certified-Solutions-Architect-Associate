# LinkedIn post: 2.5 Internet Gateway

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the Internet Gateway lesson.

Image to attach: `linkedin-image.svg` (open in a browser, export as 1200×1200 PNG; a PNG export is included).

---

```text
IGW attached ✅ Route to IGW ✅ Port 80 open ✅
Still: "This site can't be reached." 🤯

This was ShopFast's launch-day landing page. The fix took one minute. Finding it took an hour.

🧠 The Internet Gateway is the main gate of your gated housing society.
The public IP is the postal address visitors use to find you.

🔍 What every engineer should know:

🚪 IGW = two-way door between your VPC and the internet
One per VPC. Free. Highly available. No bandwidth limit.

🔁 It does 1:1 NAT
Public IP 13.234.10.21 ⇄ private IP 10.0.0.25. No public IP = nothing to translate.

🔑 4 keys for internet access (ALL must be true):
1️⃣ IGW attached to the VPC
2️⃣ Route 0.0.0.0/0 → igw in the subnet's route table
3️⃣ Public IP or Elastic IP on the resource
4️⃣ Security group + NACL allow the port

📦 IGW vs NAT gateway
IGW = in and out. NAT = out only, for private servers (and it exits through the IGW).

🌐 IPv6? Use an egress-only IGW for outbound-only access.

🏭 How ShopFast (our 10M-user e-commerce app) does it:
Only the load balancer and NAT gateways face the IGW.
Customer → IGW → ALB → ECS task (no public IP) → NAT → IGW → payment API.
WAF + Shield guard what comes through the gate.

⚠️ Mistake to avoid:
Launching a server in a public subnet with no public IP.
Key 3 was missing. That was the whole incident.
Fix: attach an Elastic IP (💰 $0.005/hour), or better, serve static pages from S3 + CloudFront.

💬 Which of the 4 keys has caught you out the most? 👇

#AWS #DevOps #CloudComputing #AWSNetworking #VPC #InternetGateway #SolutionsArchitect #LearningInPublic
```

---

**Character count:** 1560 / 2000 (including spaces, emojis and hashtags; counted as Unicode characters).
