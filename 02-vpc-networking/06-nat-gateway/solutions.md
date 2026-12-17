# 2.6 NAT Gateway: Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Same as the labs |

**🎓 Outcomes:** check your answers and understand *why* each result happens.

---

## 🟢 Lab 1: answers

1. **Hops:** `10.1.33.9` → `rt-app` says `0.0.0.0/0 → nat-0a` → **cross-AZ** to `nat-0a` in `public-a` → NAT rewrites the source to its EIP → `rt-public` says `0.0.0.0/0 → igw-0aa` → IGW → courier API. The courier sees the **NAT's Elastic IP**, never `10.1.33.9`.
2. **AZ-a outage:** workers in AZ-b are healthy but **can't reach the internet**, because their only exit is a NAT in AZ-a. The ALB still sends them orders, so orders pile up or fail.
3. **Extra charges:** cross-AZ data transfer (~$0.01/GB each way) on top of the NAT per-GB fee. Both apply to all AZ-b traffic.
4. **NAT moved to `app-a`:** `app-a` routes `0.0.0.0/0` to the NAT itself, and there is no route to the IGW. The NAT has no way out, so **all** outbound traffic stops.
5. **Free fix:** an **S3 gateway endpoint** added to `rt-app`. S3 traffic skips the NAT and pays no per-GB NAT fee.
6. **Redesign:** one NAT per AZ in each public subnet, and split `rt-app` into `rt-app-a → nat-a` and `rt-app-b → nat-b`. **Option 2:** one **regional NAT gateway** (no public subnet needed for it), and both app tables point to it.

💡 **Senior tip:** sharing one private route table across AZs is the real root cause. Once each AZ has its own table, fixing NAT HA is one route per table.

---

## 🟡 Lab 2: answers

**Before the NAT (step 2):**

```
Waiting up to 10 minutes for instance B (i-0bb...) to appear in SSM...
❌ B is not online in SSM. It has no route to the internet (no NAT yet?), so the agent can't call home.
```

**Why:** the SSM agent on B must call the public Systems Manager endpoint over HTTPS. `demo-private` only has the `local` route, so the packets have nowhere to go.

**After the NAT (step 5):**

```
PING google.com (142.250.183.46) 56(84) bytes of data.
64 bytes from bom12s19-in-f14.1e100.net: icmp_seq=1 ttl=116 time=2.10 ms
...
3 packets transmitted, 3 received, 0% packet loss
Outbound IP seen by the internet: 13.235.40.10
NAT Elastic IP: 13.235.40.10
```

**Why it works, in 4 steps:**

1. B sends to `0.0.0.0/0`; `demo-private` sends that to the NAT.
2. The NAT (in `demo-public`) swaps B's `10.0.16.x` for its Elastic IP.
3. `demo-public` sends `0.0.0.0/0` to the IGW, so the packet reaches Google.
4. The reply comes back to the EIP; the NAT remembers the connection and hands it to B.

**Step 7:** no inbound. A NAT only tracks connections that B starts. There is no public IP on B, and the NAT has no port forwarding.

**Cleanup trap:** if you delete the NAT in the console and stop there, `describe-addresses` still shows the Elastic IP, billed $0.005/hour (~$3.65/month). Always release it.

💡 **Senior tip:** in production, the NAT goes in its **own** small public subnet (`/26` per AZ), not the web server subnet. This lab reuses `demo-public` only to keep it simple.

---

## 🔴 Lab 3: answers

**Step 3 (single mode audit):**

```
  nat-0a1b...  state=available  mode=zonal  az=ap-south-1a  type=public  ips=[13.235.40.10]
  Private subnets routed to a NAT:
    subnet-0aa 10.0.16.0/20     ap-south-1a → nat-0a1b...
    subnet-0bb 10.0.32.0/20     ap-south-1b → nat-0a1b...  ❌ cross-AZ (subnet in ap-south-1b, NAT in ap-south-1a)
  ❌ nat-0a1b... serves 2 AZs (ap-south-1a, ap-south-1b): single point of failure.
```

**Step 4:** both app routes turn **blackhole** (the target no longer exists). Both instances print `FAILED`. This is the checkout incident: healthy containers in AZ-b, no way out.

**Step 5 (per_az):** Terraform creates `nat-b` + its EIP, recreates `nat-a`, and updates `rt-app-b` to `nat-b`. `app_route_targets` shows two different NAT IDs.

**Step 6:** only the AZ-a instance fails. In real life, the ALB health checks would also move traffic away from AZ-a, so customers barely notice.

**Step 7 (regional):** the plan **destroys** the `nat_public` subnets, their route table, both EIPs and both zonal NATs, and **creates** one `aws_nat_gateway.regional`. Things to notice:

- No public subnet and no EIP in your code. AWS manages the IPs in automatic mode. If a partner allow-lists your IPs, use manual mode or keep zonal NATs.
- The VPC still has its IGW. The regional NAT's own (auto-created) route table points to it.
- Switching resets connections. In production, do it in a maintenance window.

**Step 8:**

```
1 shared NAT (not HA)                              1,431.20
3 NATs, one per AZ                                 1,253.59
Regional NAT (~3 active AZs)                       1,253.59
3 NATs + S3/DynamoDB gateway endpoints               469.59
```

The HA design is cheaper than the single NAT here, because the single NAT adds cross-AZ charges on 2/3 of the traffic. The real saving is the **free gateway endpoints**.

💡 **Senior tip:** HA and cost are not always a trade-off. Per-AZ NATs remove cross-AZ fees. Gateway endpoints remove most of the per-GB fee.
