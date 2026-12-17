# 2.3 Subnets: Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Same as the labs (free) |

**🎓 Outcomes:** check your answers and understand *why* each result happens.

---

## 🟢 Lab 1: answers

| Subnet | Total | Usable | Why |
|---|---|---|---|
| `10.0.0.0/24` | 256 | **251** | 2^8 − 5 |
| `10.0.16.0/20` | 4,096 | **4,091** | 2^12 − 5 |
| `10.0.64.0/26` | 64 | **59** | 2^6 − 5 |
| `10.0.100.0/28` | 16 | **11** | Smallest subnet AWS allows |

**1,500 tasks:** a `/22` gives 1,019 (too small). A `/21` gives **2,043**, so `/21` is the smallest that fits. ShopFast still picks `/20` to leave room for growth and deployments (during a rolling deploy old and new tasks run together, so IP use can double).

---

## 🟡 Lab 2: answers

```
|  shopfast-lab23-public-a | ap-south-1a | 10.0.0.0/24  |  251 |
|  shopfast-lab23-public-b | ap-south-1b | 10.0.1.0/24  |  251 |
|  shopfast-lab23-app-a    | ap-south-1a | 10.0.16.0/20 | 4091 |
|  shopfast-lab23-app-b    | ap-south-1b | 10.0.32.0/20 | 4091 |
|  shopfast-lab23-data-a   | ap-south-1a | 10.0.64.0/24 |  251 |
|  shopfast-lab23-data-b   | ap-south-1b | 10.0.65.0/24 |  251 |
```

**Step 3:** `10.0.20.0/24` sits inside `10.0.16.0/20` (which covers `10.0.16.0`–`10.0.31.255`). AWS rejects it with `InvalidSubnet.Conflict`.

💡 **Senior tip:** all six subnets are still "private" right now. None has an Internet Gateway route yet. Names don't make a subnet public; routes do (lesson 2.4).

---

## 🔴 Lab 3: answers

**Plan output (shortened):**

```
  # aws_subnet.this["app2-a"] will be created
  # aws_subnet.this["app2-b"] will be created
Plan: 2 to add, 0 to change, 0 to destroy.
```

**Why nothing is destroyed:** you added new map keys. Existing keys (`app-a`, `app-b`) are untouched. If you had *edited* the CIDR of `app-a`, Terraform would plan **destroy + create**, which fails while tasks still use the subnet.

**Safe rollout order:**

1. Apply the new `/20` subnets.
2. Add them to the ECS service's `network_configuration.subnets` (or the EKS node group).
3. New tasks land in the big subnets. Remove the old `/24`s from the service later, once empty.
