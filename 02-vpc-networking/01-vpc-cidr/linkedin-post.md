# LinkedIn post: 2.1 VPC CIDR

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the VPC CIDR lesson.

Image to attach: `linkedin-image.svg` (open in a browser, export as 1200×1200 PNG; a PNG export is included as `linkedin-image.png`).  Alternative: `image-prompt.md` for AI image tools.

Quiz answer for your reply: a /27 has 32 addresses, minus 5 reserved = **27 usable**.

---

```text
Two companies merged. Their AWS networks couldn't talk to each other.
The reason? Both VPCs were 10.0.0.0/16. 😬

A 1-day integration became a 3-month migration.
All because of one line of CIDR nobody planned.

🧠 Think of an IP address like a postal address:
society code + flat number.
CIDR tells you how much is fixed (the society) and how much is free (the flats).

🔍 CIDR in 6 points:

📮 192.168.0.0/16 → the first 16 bits are fixed
That leaves 16 free bits = 2^16 = 65,536 addresses.

📐 Bigger number after the slash = smaller network
/16 = 65,536 · /20 = 4,096 · /24 = 256 · /28 = 16

🏗️ AWS VPCs can be /16 (biggest) to /28 (smallest)

🚫 AWS keeps 5 IPs in every subnet
Network, router, DNS, 1 spare, broadcast. A /24 gives you 251, not 256.

🏠 Use private ranges: 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16
Avoid 192.168.x for real workloads: it clashes with home Wi-Fi on VPN.

💰 CIDRs are free. Fixing an overlap later costs months.

🏭 How ShopFast (our 10M-user store) plans it:
• Company range 10.0.0.0/8, one /12 per Region
• One /16 per environment: prod 10.0, staging 10.1, dev 10.2
• DR in Singapore: 10.16.0.0/16
• /20 app subnets (Fargate gives every task its own IP)
• /24 public and data subnets, plus a spare /17 for growth
Terraform's cidrsubnet() carves it, so no typos.

⚠️ Mistake to avoid:
/24 subnets for EKS or Fargate.
On sale day pods fail with "insufficient IP addresses".
Fix: /20 app subnets, or add a secondary CIDR like 100.64.0.0/16 for pods.

💬 Quick quiz: how many usable IPs does AWS give you in a /27?
Answer in the comments 👇

#AWS #DevOps #CloudComputing #Networking #VPC #CIDR #Terraform #LearningInPublic
```

---

**Character count:** 1646 / 2000 (including spaces, emojis and hashtags; counted as Unicode characters).
