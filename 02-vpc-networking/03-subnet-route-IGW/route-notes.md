# 2.4 Route tables: the road signs of the ShopFast VPC

| | |
|---|---|
| **Level** | Beginner → Intermediate → Advanced (each part is labelled) |
| **Prerequisites** | [2.3 Subnets](../03-subnets/notes.md); AWS CLI v2 signed in via `aws configure sso` |
| **Estimated cost** | Route tables are **free**. NAT gateway (only mentioned, not needed for labs): 💰 ~$0.056/hour + ~$0.056/GB in `ap-south-1`. |
| **Time** | 45 minutes with labs |

**🎓 Learning outcomes.** After this lesson you can:

1. Read a route table and say exactly where a packet will go.
2. Explain the `local` route, the main route table and subnet association.
3. Use longest prefix match to settle "which route wins?".
4. Build public, private and isolated route tables with the Console, the CLI and Terraform.

---

## 1. 🎯 Why this matters

> **Monday, 11:40 AM.** ShopFast launches a new `payments` subnet for the payment-callback service.
> Orders start piling up as "pending". The service can't reach the payment provider's API.
> The cause: nobody **associated** the new subnet with a route table. It silently used the **main route table**, which has no route to the internet. 2 hours of stuck orders.

Servers and subnets don't decide where traffic goes. **Route tables do.**

---

## 2. 🧠 Simple analogy

Route tables are the **road signs** inside the gated housing society.

| Housing society | AWS |
|---|---|
| A signboard at the exit of each building | **Route table** |
| One line on the sign: "City centre → Main gate" | **Route**: destination → target |
| "Any flat in this society → walk inside" (always there) | **`local` route** |
| The default signboard for any building that forgot its own | **Main route table** |
| Nailing a sign to a building | **Subnet association** |
| "Sector 5, Block B → Side gate" beats "City → Main gate" | **Longest prefix match** |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Route table:** a list of rules. Each **route** says *destination CIDR → target*.
  - Destination: where the packet wants to go, e.g. `0.0.0.0/0` (anywhere).
  - Target: the next hop, e.g. `igw-…` (Internet Gateway) or `nat-…` (NAT gateway).
- **`local` route:** every route table has `10.0.0.0/16 → local` for the VPC CIDR. You can't delete it. This is why all subnets in a VPC can talk to each other.
- **Association:** each subnet uses **exactly one** route table. One route table can serve many subnets.
- **Main route table:** created with the VPC. Any subnet **without** an explicit association uses it.

### 🟡 Intermediate

- **Three kinds of route table in ShopFast:**

| Route table | Routes | Makes the subnet… |
|---|---|---|
| `rt-public` | `local` + `0.0.0.0/0 → igw` | **Public** (in and out) |
| `rt-app-a/b/c` | `local` + `0.0.0.0/0 → nat` in the same AZ | **Private** (out only) |
| `rt-data` | `local` only | **Isolated** (no internet) |

- **Longest prefix match:** when several routes match, the **most specific** one (biggest prefix number) wins.
  - Packet to `10.0.64.10`: matches `0.0.0.0/0` and `10.0.0.0/16`. `/16` is more specific → **local**.
- **Common targets:** `igw-` Internet Gateway · `nat-` NAT gateway · `vpce-` gateway endpoint (S3, DynamoDB) · `pcx-` VPC peering · `tgw-` Transit Gateway.
- **Gateway endpoints add routes for you:** an S3 endpoint adds `pl-xxxx (S3 prefix list) → vpce-…`. S3 traffic then skips the NAT and its per-GB bill.

### 🔴 Advanced

- **Keep the main route table private.** Never add an IGW route to it. A forgotten subnet should fail **closed** (no internet), not open.
- **Blackhole routes:** if a target is deleted (e.g. the NAT gateway), the route shows `blackhole`. Traffic is dropped.
- **Edge association / gateway route table:** you can attach a route table to the IGW itself to push incoming traffic through a firewall appliance first (e.g. AWS Network Firewall).
- **Quotas:** 200 route tables per VPC and 50 routes per table by default (both can be raised).

---

## 4. 🗺️ Architecture diagram: route tables in ShopFast

```mermaid
flowchart LR
  Internet((Internet)) <--> IGW[Internet Gateway]
  subgraph VPC["shopfast-prod VPC 10.0.0.0/16"]
    direction TB
    RTP["rt-public<br/>10.0.0.0/16 → local<br/>0.0.0.0/0 → igw"]
    RTA["rt-app-b<br/>10.0.0.0/16 → local<br/>0.0.0.0/0 → nat-b<br/>pl-s3 → vpce-s3"]
    RTD["rt-data<br/>10.0.0.0/16 → local"]
    PUB["public-b 10.0.1.0/24<br/>ALB · NAT-b"] -.uses.- RTP
    APP["app-b 10.0.32.0/20<br/>ECS checkout task"] -.uses.- RTA
    DATA["data-b 10.0.65.0/24<br/>Aurora reader"] -.uses.- RTD
  end
  RTP --> IGW
  RTA --> PUB
```

**The concrete example: one ECS task, three trips.** The checkout task at `10.0.33.140` (subnet `app-b`) looks at `rt-app-b`:

| Trip | Destination | Matching routes | Winner | Goes via |
|---|---|---|---|---|
| Save the order in Aurora | `10.0.65.20` | `0.0.0.0/0`, `10.0.0.0/16` | `/16` (more specific) | **local** |
| Call the payment API | `52.66.14.7` | `0.0.0.0/0` only | `0.0.0.0/0` | **nat-b** → IGW |
| Upload an invoice PDF to S3 | S3 IP in `pl-s3` | `0.0.0.0/0`, `pl-s3` | prefix list | **vpce-s3** (free, no NAT) |

---

## 5. ⚖️ When to use / when NOT to use

| Situation | Do this | Not this |
|---|---|---|
| New subnet | Associate it **explicitly** with the right route table | Rely on the main route table |
| Main route table | Leave it with `local` only | Add `0.0.0.0/0 → igw` "to make things work" |
| Private app subnets in 3 AZs | One route table per AZ, each to its own-AZ NAT | One shared table pointing at one NAT |
| Data subnets | One shared table, `local` only | Any internet route |
| Heavy S3 / DynamoDB traffic | Gateway endpoint route (free) | All of it through NAT 💰 |
| Need to inspect inbound traffic | Gateway route table + firewall | Agents on every server |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **VPC console → Route tables → Create route table.** Name `shopfast-lab-rt-public`, pick your lab VPC.
2. **Routes tab → Edit routes → Add route:** `0.0.0.0/0` → **Internet Gateway** → your IGW. Save.
3. **Subnet associations tab → Edit subnet associations →** tick `public-a` and `public-b`. Save.
4. Open the **main** route table (column **Main = Yes**). Confirm it has only the `local` route.

### 6b. AWS CLI 🟡

Full script: [`code/cli/create-route-tables.sh`](code/cli/create-route-tables.sh).

```bash
export AWS_REGION=ap-south-1

# Create the public route table
RT_PUB=$(aws ec2 create-route-table --vpc-id $VPC_ID --query 'RouteTable.RouteTableId' --output text)
echo $RT_PUB             # Expected: rtb-0a1b2c3d4e5f67890

# Add the default route to the Internet Gateway
aws ec2 create-route --route-table-id $RT_PUB --destination-cidr-block 0.0.0.0/0 --gateway-id $IGW_ID
# Expected: { "Return": true }

# Associate a subnet (this is the step that was forgotten in the incident)
aws ec2 associate-route-table --route-table-id $RT_PUB --subnet-id $PUB_A
# Expected: { "AssociationId": "rtbassoc-...", "AssociationState": { "State": "associated" } }

# Find subnets with NO explicit association (they silently use the main table)
python3 code/cli/route_audit.py --vpc-id $VPC_ID
# Expected: lists every subnet, its route table, MAIN/explicit, and whether it is public, private or isolated
```

### 6c. Terraform 🔴

Folder: [`code/terraform/`](code/terraform/). The key part:

```hcl
# Public: local + default route to the Internet Gateway
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-rt-public" }
}

resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

# Explicit association for EVERY subnet. No subnet falls back to the main table.
resource "aws_route_table_association" "public" {
  for_each       = aws_subnet.public
  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- Main route table = `local` only. A forgotten subnet gets no internet, which is the safe failure.
- Data route table has no `0.0.0.0/0` at all. Aurora can't reach the internet even if hacked.
- Changes to route tables go through Terraform and pull requests, never the console.

### 📈 Scalability & HA
- One app route table **per AZ**, each pointing at the NAT in its own AZ. One bad AZ can't cut the others off.
- Route tables are part of the VPC's routing. They have no servers to fail and need no scaling.

### 👀 Monitoring & alerts
- **CloudTrail** + **EventBridge** rule on `CreateRoute`, `ReplaceRoute`, `DeleteRoute`, `ReplaceRouteTableAssociation` → SNS alert to the platform team.
- **AWS Config** rule to flag subnets using the main route table, or blackhole routes.
- **VPC Reachability Analyzer** to prove "can app-b reach the payment API?" before a launch.

### 💰 Cost
- Route tables and routes: free.
- The **targets** cost money: NAT gateway per hour + per GB. Send S3 and DynamoDB through free gateway endpoints.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What happens | Fix |
|---|---|---|
| Forgetting to associate a new subnet | It uses the main table; traffic goes nowhere (or everywhere) | Always associate explicitly; audit with `route_audit.py` |
| IGW route on the main route table | Every new subnet becomes public by accident | Keep main = `local` only |
| All AZs pointing at one NAT | One AZ outage kills outbound traffic for all | One route table + NAT per AZ |
| Deleting a NAT but not its route | Route turns `blackhole`, calls time out | Replace the route first |
| Expecting the route table to block ports | Route tables only pick a path | Use security groups and NACLs (lesson 2.6) |

---

## 9. 🧪 Practice lab

Three exercises are in [labs.md](labs.md), with answers in [solutions.md](solutions.md). Each ends with a 🧹 cleanup.

---

## 10. 🎤 Interview & certification questions

1. **A new subnet can't reach the internet, but the "public" route table has an IGW route. Why?** The subnet isn't associated with that route table. It uses the main route table instead.
2. **Routes `0.0.0.0/0 → nat-b` and `172.20.0.0/16 → vgw-123` (VPN to the head office) both exist. Where does `172.20.5.9` go?** To `vgw-123`. Both match, but `/16` is more specific than `/0`.
3. **Can you delete the `local` route?** No.
4. **Private instances must download from S3 without NAT charges. How?** Add an S3 gateway endpoint to the private route tables. It is free.
5. **How many route tables can one subnet use at once?** One.

---

## 11. 📝 Cheat sheet

Quick revision is in [cheatsheet.md](cheatsheet.md).

---

**Next:** [2.5 Internet Gateway](../05-internet-gateway/notes.md), the main gate that `0.0.0.0/0 → igw` points to.
