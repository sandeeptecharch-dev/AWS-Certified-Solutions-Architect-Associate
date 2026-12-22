# LinkedIn post: 11.4 Network Firewall and Firewall Manager

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the Network Firewall and Firewall Manager lesson.

Image to attach: `linkedin-image.png` (1200×1200, exported from `linkedin-image.svg`, which opens in any browser).

---

```text
A poisoned npm package sent our secrets out over normal HTTPS.
The security group said "443 to anywhere is fine". Nobody noticed for 19 days. 😬

Security groups know IPs and ports. They can't read domain names.

🧠 Think of a gated housing society:
Security group = the guard at each flat's door.
Network Firewall = the checkpost with a baggage scanner on the only road out.
Firewall Manager = the federation office that gives every society the same rulebook.

🔍 What to remember:

🧳 Network Firewall allows only the domains you list
📋 Strict order + default deny: no match, no exit
🔁 Requests AND replies must pass the same firewall
🏛️ Firewall Manager inspects nothing. It manages WAF, security groups and firewalls in all accounts
📸 It needs AWS Config on in every account, or it is blind

🏭 How ShopFast (10M users) uses them:
One Network Firewall on the Transit Gateway checks traffic between VPCs and to the internet. The same attack today: dropped, with an alert naming the server.
Then ShopFast bought a company with 12 AWS accounts, one with MySQL open to the world. A Firewall Manager policy put it on the security report the same day.

⚠️ Mistake to avoid:
Creating the firewall and forgetting the route tables. It inspects nothing and still bills ~$288 a month per endpoint (Mumbai).

💰 For 20 VPCs, one central firewall costs about $1,341 a month. A firewall in every VPC: $17,626.

💬 Could a server in your VPC talk to any website right now? Check, then tell me 👇

#AWS #DevOps #CloudSecurity #NetworkFirewall #FirewallManager #AWSNetworking #SolutionsArchitect #LearningInPublic
```

---

**Character count:** 1592 / 2000 (including spaces, emojis and hashtags; 1604 if emojis are counted as two).
