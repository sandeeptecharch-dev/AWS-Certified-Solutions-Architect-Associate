# 11.4 Network Firewall & Firewall Manager: Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Check your answers and understand *why* each one is right |

---

## 🟢 Lab 1: Be the firewall

### Parts A and B

| # | Connection | Verdict | Step | Why |
|---|---|---|---|---|
| 1 | orders-api → `api.razorpay.com` | ✅ PASS | 300 | On the domain list |
| 2 | dev → payments API | ⛔ DROP | 100 | Non-prod may never start a connection to payments |
| 3 | reviews-service → port 4444 | ⛔ DROP | 100 | Only port 443 may leave |
| 4 | email-worker → `api.sendgrid.com` | ⛔ DROP | default | Not on the list yet |

5. The client wrote `github.com` in the **SNI**, but the IP belongs to the attacker. A domain list reads the name, not the owner of the IP.
   - **Resolved IP validation** (`AWS_ROUTE_53_RESOLVED_DOMAIN`) checks that the IP came from a real DNS answer for that name.
   - **TLS inspection** checks the real certificate. **Active threat defense** helps too, if AWS already knows the server is bad.
6. Add `api.sendgrid.com`. Five connections pass and four are dropped. **Lesson:** run in alert mode first and find these before customers do.

### Part C

7. **Isolate `10.0.48.77`** (reviews-service). It tried an unknown domain, a strange port *and* outside DNS. Real apps don't do that. Swap its security group for one with no rules, keep the disk for investigation, and change every secret it could read.
   **Call the owner of `10.0.16.90`** (email-worker). One well-known domain, the same each time: a missing dependency.

### Part D

8. **No.** AWS Config isn't recording security groups there, so Firewall Manager **could not look**. "0 violations" means "0 seen". Turn on the Config recorder, then check again.
9. The firewall exists, but a route sends internet traffic straight to the internet gateway. Firewall Manager doesn't change route tables. The **VPC owner** must point `0.0.0.0/0` at the endpoint, and add the edge route for replies.

### Part E

10. Only **$200** (2 policies × $100). The other **$3,460** is the 12 firewall endpoints. The policy is cheap; what it creates is not.

---

## 🟡 Lab 2: Build the policy

- **Step 1:** you lose **Systems Manager**, so no shell and no test commands in Lab 3. The agent talks to `ssm.ap-south-1.amazonaws.com` and similar names. In production, use VPC endpoints for this, because `.amazonaws.com` also allows anyone's S3 bucket.
- **Step 3:** strict order gives you a checklist. Priorities 100 and 300 leave a gap, so you can add 200 later without renumbering.
- **Step 4:** `block` is not a Suricata action. Valid ones here: `pass`, `drop`, `reject`, `alert`. **Put `--dry-run` in your CI pipeline**, so a bad rule fails in the pull request and not in production.
- **Step 6:** a single student account isn't in an organization, so Firewall Manager can't be used. That is also the answer to "should I use it for one account?" No: use Terraform.

---

## 🔴 Lab 3: Try to break out

### Step 2: the three route tables

| Route table | Attached to | Route |
|---|---|---|
| App | App subnet | `0.0.0.0/0` → firewall endpoint |
| Firewall | Firewall subnet | `0.0.0.0/0` → internet gateway |
| Edge | **Internet gateway** | `10.0.16.0/24` → firewall endpoint |

### Step 3: why each result

| Test | Result | Reason |
|---|---|---|
| 1 `github.com` | Works | `.github.com` is on the list |
| 2 AWS API | Works | `.amazonaws.com` is on the list |
| 3 `example.com` | Timeout (28) | The handshake starts, the client says "example.com", no rule matches, default drop |
| 4 Port 80 | Timeout (28) | Rule 1149002: only 443 may leave |
| 5 Port 8443 | Timeout (28) | Same rule. The name was fine, the port wasn't |
| 6 False SNI | **Not** 28 | The packets reached example.com's server |

- Why a timeout and not an error? `drop` is silent. `reject` sends a reset, so the app fails fast. Many teams use `reject` for internal apps and `drop` for the internet.

### Step 5

The firewall saw the allowed name `github.com`, so a **pass** rule matched. Pass doesn't write an alert. **That is the danger:** no log line at all. FLOW logs would still show the real destination IP.

### Step 6

Changes to a rule group reach the endpoints in a short time, without a restart. In production, make this change with a pull request to the Terraform `allowed_domains` list, never in the console.

### Step 7: no edge route

**Every test fails**, even test 1.
- The request goes out through the firewall. The reply comes back to the internet gateway and goes **straight** to the server.
- The firewall never sees the reply, so it can't follow the connection. This is **asymmetric routing**.
- You also lose Systems Manager, because it uses the same path.

> 🧹 Did you run `./cleanup.sh`? 💰 $0.395 an hour is waiting for the answer.
