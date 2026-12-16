# 2.2 VPC Foundations: Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Same as the labs |

**🎓 Outcomes:** check your answers and understand *why* each result happens.

---

## 🟢 Lab 1: answers

| Question | Answer | Why |
|---|---|---|
| How many route tables? | **4**: main + 1 public + 2 private | The wizard makes one private table per AZ so you can add a per-AZ NAT later without redesign |
| Which has a route to `igw-`? | Only the **public** route table | That route is what makes a subnet public |
| Which tables link to the S3 endpoint? | The **private** route tables | A gateway endpoint works by adding a route (prefix list `pl-…` → `vpce-…`) to the tables you select |
| Available IPs in a `/20` | **4,091** | 4,096 − 5 reserved (network, router, DNS, future, broadcast) |

💡 **Senior tip:** the main route table is attached to nothing in the map. Good. Any new subnet you forget to associate falls back to it, so it must stay private.

---

## 🟡 Lab 2: answers

**Step 2 output (no NAT):**

```
SUBNET                     CIDR               AZ             ROUTE-TABLE              TYPE
subnet-0a1...              10.0.0.0/24        ap-south-1a    rtb-0pub...              PUBLIC
subnet-0b2...              10.0.1.0/24        ap-south-1b    rtb-0pub...              PUBLIC
subnet-0c3...              10.0.16.0/20       ap-south-1a    rtb-0appa...             ISOLATED
subnet-0d4...              10.0.32.0/20       ap-south-1b    rtb-0appb...             ISOLATED
```

**Step 3 (route deleted):** all four become `ISOLATED`.

- The subnet resource didn't change. Only its route table did.
- An instance with a public IP in that subnet would now be unreachable, and couldn't reach the internet either.
- In real life this exact change (someone "cleaning up" routes) is a common cause of outages. Alert on `DeleteRoute` / `ReplaceRoute` via CloudTrail + EventBridge.

**Optional NAT step:** app subnets show `PRIVATE-NAT`. Both point at one NAT in AZ-a, which is the dev pattern. Lab 3 shows why prod needs more.

**Why the cleanup order matters:**

1. NAT gateway first (it holds an ENI in the public subnet, so the subnet can't be deleted until it's gone).
2. Subnets, then non-main route tables.
3. Detach + delete the IGW (a VPC with an attached IGW can't be deleted).
4. VPC (also deletes the main route table, default NACL and default SG).
5. Release the Elastic IP (idle public IPv4 still costs $0.005/hour).

---

## 🔴 Lab 3: answers

**Step 2, "old prod" plan:**

```
# aws_route.app_egress[0]  nat_gateway_id = (known after apply)  -> aws_nat_gateway.this[0]
# aws_route.app_egress[1]  nat_gateway_id = (known after apply)  -> aws_nat_gateway.this[0]
# aws_route.app_egress[2]  nat_gateway_id = (known after apply)  -> aws_nat_gateway.this[0]
Plan: ... aws_nat_gateway.this[0], aws_eip.nat[0] ...
```

All three AZs depend on one NAT in one AZ. If that AZ is impaired, **AZ-b and AZ-c lose outbound internet** even though their own servers are healthy. Payments, email and any third-party API calls fail.

**Step 3, fixed plan:** 3 EIPs, 3 NATs (one in each public subnet), and `app_egress[i] → this[i]`.

**Step 4, cost:**

| Design | NAT hours/month | Approx. monthly (ap-south-1, before data) |
|---|---|---|
| 1 NAT | 730 | 730 × $0.056 ≈ **$41** |
| 3 NATs | 2,190 | 2,190 × $0.056 ≈ **$123** |

Plus 3 public IPv4 addresses (~$3.6 each). Data processing (~$0.056/GB) is the same in both designs, but the single NAT **also adds cross-AZ charges** (~$0.01/GB each way) for AZ-b and AZ-c traffic. At high volume the HA design can cost about the same.

**Step 6, sample note to manager:**

> **Risk:** all three AZs send internet traffic through one NAT gateway in AZ-a. An AZ-a issue stops payments in every AZ (this caused last Black Friday's outage).
> **Fix:** one NAT per AZ, each AZ routes to its own (Terraform: `single_nat_gateway = false`). Alternative: a regional NAT gateway.
> **Cost:** about +$82/month, partly offset by removing cross-AZ data charges. Recommend we ship it before the next sale.

**Alternative answer that also scores full marks:** use a **regional NAT gateway** (`--availability-mode regional`, Nov 2025). One ID for all AZs, automatic expansion, no public subnet needed. Check your Terraform AWS provider version supports it before adopting it in code.

---

Back to: [notes.md](notes.md) · [labs.md](labs.md) · [cheatsheet.md](cheatsheet.md)
