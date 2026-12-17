# LinkedIn post: 2.9 VPC Connectivity Options

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the VPC Connectivity Options lesson (peering, Transit Gateway, Site-to-Site VPN, Client VPN, Direct Connect).

Image to attach: `linkedin-image.svg` (open in a browser, export as 1200×1200 PNG; a PNG export, `linkedin-image.png`, is included).

---

```text
ShopFast peered payments to shared-services, and shared-services to prod.
Payments still could not reach prod. 🤯
VPC peering is NOT transitive. That one rule shaped our whole network.

🧠 Think of your VPCs as gated societies:
Peering = a footbridge between two.
Transit Gateway = the central bus terminal.
VPN = an armoured van on the public highway.
Direct Connect = your own private expressway.

🔍 5 ways to connect, and when to pick each:

🌉 VPC Peering
1-to-1, no hourly fee. No transit, and no overlapping CIDRs.
Use it for 2-3 VPCs or one heavy data flow.

🚌 Transit Gateway
One hub for hundreds of VPCs, VPNs and DX.
Route tables keep dev away from prod. $0.07/hr per attachment + $0.02/GB (Mumbai).

🚐 Site-to-Site VPN
IPsec over the internet. Live in minutes.
Always 2 tunnels in 2 AZs. Use BGP so failover is automatic.

💻 Client VPN
For people, not networks. Laptop to VPC with SSO + MFA.
Turn on split tunnel so Netflix doesn't ride your NAT bill.

🛣️ Direct Connect
Private fibre: steady speed, low jitter, cheaper data out.
Weeks to set up, not encrypted by default (add MACsec or VPN over DX).

🏭 How ShopFast (10M users) runs it:
20 VPCs on one Transit Gateway in ap-south-1.
The warehouse uses DX at 2 Mumbai locations, with a VPN as backup.
Staff use Client VPN with SSO. One heavy prod-to-analytics flow stays on peering to skip TGW's per-GB fee.

⚠️ Mistake to avoid:
Configuring only tunnel 1 on the warehouse router.
AWS maintains one tunnel at a time. Our stock sync went dark at 2 AM.

💡 Interview tip:
"Consistent bandwidth to on-prem" → Direct Connect.
"Quick and encrypted over the internet" → Site-to-Site VPN.
"A peers B, B peers C, A needs C" → Transit Gateway.

💬 Which one confused you most when you started: peering, TGW or DX? 👇

#AWS #DevOps #CloudComputing #AWSNetworking #TransitGateway #DirectConnect #SolutionsArchitect #LearningInPublic
```

---

**Character count:** 1876 / 2000 (including spaces, emojis and hashtags; counted as Unicode characters).
