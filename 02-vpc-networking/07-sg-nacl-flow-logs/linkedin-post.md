# LinkedIn post: 2.7 Security Groups, NACLs & Flow Logs

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the Security Groups, NACLs & VPC Flow Logs lesson.

Image to attach: `linkedin-image.svg` (open in a browser, export as 1200×1200 PNG; a PNG export, `linkedin-image.png`, is included).

---

```text
Our orders database was open to the whole VPC "just for a quick debug".
3 weeks later, a hacked marketing container walked right in. 🤯
One security group rule. One missing log. One very long week.

🧠 Think of your VPC as a gated society:
Security group = the guard at each flat's door. Remembers who went out.
NACL = the checkpost at the building gate. Remembers nobody.
Flow Logs = the visitor register. Who came, where, allowed or not.

🔍 What every AWS engineer should know:

🛡️ Security groups are stateful and allow-only
Replies come back automatically. You can't write a "deny".

🔗 Reference SGs, not IP ranges
"5432 from sg-app" follows your ECS tasks when their IPs change. "5432 from 10.0.0.0/16" lets everyone in.

🚧 NACLs are stateless, top-down, first match wins
Allow the replies too: ephemeral ports 1024-65535. A deny at rule 200 after an allow at 100 never fires.

📒 Flow Logs record metadata, not payload
ACCEPT in + REJECT out on the same flow = a NACL is eating your replies.

🕵️ Behind a NAT? Read pkt-srcaddr
srcaddr is the NAT. pkt-srcaddr is the real sender.

💰 Watch the bill
In Mumbai, CloudWatch Logs costs $0.67/GB. S3 delivery is $0.335/GB (+$0.058 for Parquet).

🏭 How ShopFast (10M users) runs it:
ALB → app → Aurora chained by SG references. The DB SG has zero outbound rules.
Data subnets get a NACL that only talks to app subnets.
ALL flows go to S3 as Parquet for Athena. Only REJECTs go to CloudWatch, with an alarm on port 5432.

⚠️ Mistake to avoid:
A NACL with "in 5432, out 5432". The reply goes to port 49152, not 5432.
That one line timed out every checkout during a sale.

💡 Interview tip:
"Block one IP" → NACL deny or WAF.
"Return traffic blocked" → NACL ephemeral ports.
"Who sent traffic through the NAT?" → Flow Logs pkt-srcaddr.

💬 Have you ever lost an hour to a missing ephemeral port rule? 👇

#AWS #DevOps #CloudSecurity #AWSNetworking #VPC #CloudComputing #SolutionsArchitect #LearningInPublic
```

---

**Character count:** 1945 / 2000 (including spaces, emojis and hashtags; counted as Unicode characters).
