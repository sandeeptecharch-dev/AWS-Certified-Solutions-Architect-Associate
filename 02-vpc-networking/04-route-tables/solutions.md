# 2.4 Route tables: Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Same as the labs (free) |

**🎓 Outcomes:** check your answers and understand *why* each result happens.

---

## 🟢 Lab 1: answers

| Packet to | Matching routes | Winner | Target |
|---|---|---|---|
| `10.0.64.10` | `0.0.0.0/0`, `10.0.0.0/16` | `/16` | **local** |
| `142.250.183.4` | `0.0.0.0/0` | `/0` | **nat-a** |
| `172.20.8.15` | `0.0.0.0/0`, `172.20.0.0/16` | `/16` | **vgw-hq** |
| S3 address | `0.0.0.0/0`, `pl-s3` | prefix list (more specific) | **vpce-s3** |
| `10.1.4.4` | `0.0.0.0/0` only | `/0` | **nat-a**, then dropped |

**The last one is the trap.** `10.1.4.4` is a private address. The NAT sends it to the internet, where private addresses are not routed, so it never arrives. To reach the staging VPC you need a peering or Transit Gateway route (lesson 2.8).

---

## 🟡 Lab 2: answers

```
VPC vpc-0a1b2c3d4e5f67890  (main route table rtb-0main...)
SUBNET                         CIDR             ROUTE TABLE              ASSOC    TYPE      DEFAULT ROUTE
shopfast-lab24-public-a        10.0.0.0/24      rtb-0pub...              explicit public    igw-0abc...
shopfast-lab24-app-a           10.0.16.0/20     rtb-0app...              explicit isolated  -
shopfast-lab24-data-a          10.0.64.0/24     rtb-0data...             explicit isolated  -

No problems found. ✅
```

**Why `app-a` is "isolated" here:** the free lab has no NAT gateway. In production `rt-app-a` gets `0.0.0.0/0 → nat-a` and becomes **private**. Same subnet, same servers; only one route changes the behaviour.

💡 **Senior tip:** in the Resource map, the main route table has no subnets attached. That is exactly what you want.

---

## 🔴 Lab 3: answers

**Step 3 audit line:**

```
payments-a                     10.0.70.0/24     rtb-0main...             MAIN     isolated  -  ⚠️ uses main table
```

The subnet has no explicit association, so AWS uses the main route table. Terraform locked the main table to `local` only, so the subnet has no internet. In the incident, that is why payment callbacks timed out.

**Why "fail closed" is still the right design:** if the main table had an IGW route, the forgotten subnet would have been **public** instead. A database dropped there by mistake could be exposed. A broken feature is easier to recover from than a data leak.

**Step 5 audit line:**

```
payments-a                     10.0.70.0/24     rtb-0app-a...            explicit isolated  -
```

Now it shares `rt-app-a`. With `enable_nat_gateway = true` the type becomes **private** with `nat-…` as the default route.

**Production guard rails:** an AWS Config rule or a CI check that fails when `route_audit.py` returns a non-zero exit code.
