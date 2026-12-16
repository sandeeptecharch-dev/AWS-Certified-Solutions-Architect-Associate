# 2.1 VPC CIDR: Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Free |

**🎓 Outcomes:** check your answers and learn the shortcut behind each one.

---

## 🟢 Lab 1: answers

| Q | `10.0.0.0/16` | `192.168.0.0/16` | How to get it fast |
|---|---|---|---|
| a. Free host bits | 16 | 16 | 32 − 16 |
| b. Total addresses | 65,536 | 65,536 | 2^16 (= 256 × 256, like the slide's grid) |
| c. First / last | `10.0.0.0` → `10.0.255.255` | `192.168.0.0` → `192.168.255.255` | Fixed part stays; free part goes from all 0s to all 1s |
| d. Mask | `255.255.0.0` | `255.255.0.0` | One `255` per fixed octet |
| e. `/24` subnets | 256; 3rd = `10.0.2.0/24` | 256; 3rd = `192.168.2.0/24` | 2^(24−16) = 256; counting starts at 0 |

**f.** In `10.0.2.0/24`: `10.0.2.0` network, `.1` VPC router, `.2` DNS, `.3` future use, `.255` broadcast → **251 usable** (`.4` to `.254`).

**g.** `192.168.0.0/24`: 8 free bits, 2^8 = **256** addresses. `/16` has more: a **higher prefix means fewer addresses**.

**h.** Class A (`10.x`), Class B (`172.16.x`), Class C (`192.168.1.x`). CIDR replaced these fixed sizes, so in AWS you can use `10.0.0.0/16` even though `10.x` was "Class A".

**i.** 128 − 56 = **72** free bits → 2^72 ≈ 4.7 × 10^21 addresses. AWS picks this block for you, and the addresses are public.

**Step 2:** `10.0.16.37` = `00001010.00000000.00010000.00100101`. With `/16`, the first 16 bits (`00001010 00000000`) are the network; the last 16 are the host.

**Bonus table:**

| CIDR | Total IPs | Usable in an AWS subnet |
|---|---|---|
| `10.0.0.0/18` | 16,384 | 16,379 |
| `10.0.0.0/20` | 4,096 | 4,091 |
| `10.0.0.0/26` | 64 | 59 |
| `10.0.0.0/28` | 16 | 11 |
| `10.0.0.0/29` | 8 | **Not allowed** (smaller than `/28`) |

💡 **Shortcut:** memorise `/24 = 256`. Each step down the prefix doubles it, each step up halves it.

---

## 🟡 Lab 2: answers

**Step 2:**

| Question | Answer | Why |
|---|---|---|
| Staging app subnet, `ap-south-1b` | `10.1.32.0/20` | `cidrsubnet("10.1.0.0/16", 4, 2)`: the 3rd `/20` block (2 × 16 = 32) |
| Dev database subnets | `10.2.64.0/24`, `10.2.65.0/24` | `/24` blocks #64 and #65; dev has 2 AZs |
| Prod spare | `10.0.128.0/17` | The upper half of the `/16` is kept for growth |

**Step 3:** `OK: 24 CIDRs, no overlaps.` (prod 9 + staging 9 + dev 6). Every environment has its own `/16`, so subnets can never collide across environments.

**Step 4:** a `qa` block with `10.3.0.0/24`, `10.3.16.0/20`, `10.3.64.0/24`… Adding an environment is one line, and the layout is identical to the others. That's the point of generating CIDRs.

**Step 5:** `Error: Invalid value for variable … Every vpc_cidr must be a valid /16`. Without the validation block, a `/20` would silently produce subnets 16× smaller than intended. **Validate inputs in every Terraform module.**

**Step 6:** `create-cidr-lab-vpc.sh` output:

```
VPC vpc-0... 10.2.0.0/16
10.2.0.0/24   ap-south-1a  251
10.2.1.0/24   ap-south-1b  251
10.2.16.0/20  ap-south-1a  4091
10.2.32.0/20  ap-south-1b  4091
10.2.64.0/24  ap-south-1a  251
10.2.65.0/24  ap-south-1b  251
```

The subnets are not "public" or "private" yet. Only their names say so. Route tables make that real, in lesson 2.2.

---

## 🔴 Lab 3: answers

### Part A

```
CLASH  prod-mumbai     10.0.0.0/16   identical  quickcart-vpc   10.0.0.0/16
CLASH  prod-mumbai     10.0.0.0/16   contains   quickcart-vpn   10.0.128.0/17
CLASH  quickcart-vpc   10.0.0.0/16   contains   quickcart-vpn   10.0.128.0/17
3 overlap(s): these networks cannot be peered or routed to each other.
```

**What to tell security:**

1. QuickCart's VPC is identical to ShopFast prod. No peering, no Transit Gateway, until one side is re-IP'd.
2. QuickCart's VPN range sits inside both. Their staff on VPN couldn't reach ShopFast prod.
3. **Short-term bridge:** AWS PrivateLink to expose only the services that must talk (e.g. the orders API). It works across overlapping CIDRs.
4. **Long-term:** move QuickCart into a free block from the plan, e.g. `10.4.0.0/16` (or allocate it from IPAM).

`quickcart-office 192.168.0.0/16` doesn't clash with the plan. It would clash with staff home routers if anyone put a VPC in `192.168.x`, which is why ShopFast doesn't.

### Part B

- `list-vpc-cidrs.sh`: `10.2.0.0/16, 100.64.0.0/16`.
- New subnet: `100.64.0.0/20` with **4,091** available IPs.
- **Step 3 error** (wording may vary): the CIDR `192.168.0.0/16` is **restricted**. With a primary in `10.0.0.0/8`, `172.16.0.0/12` and `192.168.0.0/16` are blocked as secondaries. `100.64.0.0/10` is always allowed.
- **Step 4:** every route table now has `10.2.0.0/16 → local` **and** `100.64.0.0/16 → local`.

**How the EKS team uses it:** enable VPC CNI custom networking (`AWS_VPC_K8S_CNI_CUSTOM_NETWORK_CFG=true`) and create one `ENIConfig` per AZ pointing to the `100.64.x` subnets. Nodes keep `10.2.x` IPs; pods get `100.64.x` IPs. In production use `/18` pod subnets (16,379 IPs each), as in the plan.

---

Back to: [notes.md](notes.md) · [labs.md](labs.md) · [cheatsheet.md](cheatsheet.md)
