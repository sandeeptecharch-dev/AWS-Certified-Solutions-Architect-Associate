# 2.5 Internet Gateway: Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Same as the labs |

**🎓 Outcomes:** check your answers and understand *why* each result happens.

---

## 🟢 Lab 1: answers

| Ticket | Missing key | Fix |
|---|---|---|
| 1. IGW **detached** | **Key 1** | `aws ec2 attach-internet-gateway --internet-gateway-id igw-0aa --vpc-id <VPC_ID>` |
| 2. Public IP in `app-a`, route goes to NAT | **Key 2** | The default route points to a NAT, which is outbound only. Replies to inbound traffic never come back the right way. Put the server behind the ALB instead (or in a public subnet if it truly must be public). |
| 3. Public IPv4 column empty | **Key 3** | Attach an Elastic IP, or launch with a public IP |
| 4. SG allows only 22 from office | **Key 4** | Allow 443 from `0.0.0.0/0` on the ALB's SG |

💡 **Senior tip:** ticket 2 is a classic exam trap. A public IP alone does nothing if the subnet's route doesn't go to the IGW.

---

## 🟡 Lab 2: answers

**Before the IGW (step 2):**

```
shopfast-lab25-public-a        10.0.0.0/24      rtb-0pub...              explicit isolated  -
```

**After (step 4):**

```
shopfast-lab25-public-a        10.0.0.0/24      rtb-0pub...              explicit public    igw-0a1b2c3d4e5f67890
```

Nothing about the subnet changed. Only the gateway and one route did.

**Step 5 error:**

```
An error occurred (DependencyViolation) when calling the DeleteInternetGateway operation:
The internetGateway 'igw-0a1b2c3d4e5f67890' has dependencies and cannot be deleted.
```

Detach first, then delete. `cleanup.sh` does it in that order.

---

## 🔴 Lab 3: answers

**Step 3 outputs:**

```
internet_gateway_id = "igw-0a1b2c3d4e5f67890"
web_instance_id     = "i-0123456789abcdef0"
web_private_ip      = "10.0.0.87"
web_public_ip       = ""
```

**Step 4 check:**

```
✅ Key 1  IGW attached: igw-0a1b2c3d4e5f67890
✅ Key 2  rtb-0pub...: 0.0.0.0/0 -> igw-0a1b2c3d4e5f67890
❌ Key 3  public IPv4: none (assign one at launch or attach an Elastic IP)
✅ Key 4  port 80 from 0.0.0.0/0: SG sg-0abc...

Fix the ❌ key(s) above.
```

**Why:** the IGW maps a **public** IP to a private one. With no public IP, there is nothing on the internet side to map, so traffic from outside can never arrive.

**Step 5 plan:** `Plan: 1 to add, 0 to change, 0 to destroy.` Only the `aws_eip` is created and associated. The server keeps running.

**Step 6:** `<h1>ShopFast Diwali Sale</h1>` 🎉

**How ShopFast really does it:** marketing pages go to **S3 + CloudFront**, not EC2. No server, no public IP to forget, and cheaper per GB. This lab uses EC2 only to show the 4 keys.
