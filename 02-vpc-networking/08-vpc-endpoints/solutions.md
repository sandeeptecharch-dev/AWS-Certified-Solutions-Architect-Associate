# 2.8 VPC Endpoints & PrivateLink: Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Same as the labs |

**🎓 Outcomes:** check your answers and understand *why* each result happens.

---

## 🟢 Lab 1: answers

### Part A

| # | Need | Answer | Why |
|---|---|---|---|
| 1 | Receipts to S3 (Mumbai) | **Gateway** | S3, same Region, inside the VPC. Free |
| 2 | Carts in DynamoDB | **Gateway** | DynamoDB, same Region. Free |
| 3 | ECR from a no-NAT subnet | **Interface** (`ecr.api`, `ecr.dkr`) **+ S3 gateway** | Layers come from S3. Forget it = `CannotPullContainerError` |
| 4 | Session Manager | **Interface** (`ssm`, `ssmmessages`, `ec2messages`) | SSM is not S3/DynamoDB |
| 5 | On-prem → S3 over Direct Connect | **Interface** (S3 interface endpoint) | Gateway endpoints can't be used from outside the VPC |
| 6 | PayFastly partner API | **PrivateLink to a partner** (interface endpoint to their endpoint service) | Private, one-way, works with overlapping CIDRs |
| 7 | Weather API once an hour | **No endpoint (use NAT)** | Not an AWS/PrivateLink service. Tiny traffic |
| 8 | 3 TB/month to Kinesis | **Interface** (`kinesis-streams`) | 3,000 GB is far above the ~620 GB break-even |

### Part B

1. **`vpce-0s3gw`.** Longest prefix match: the S3 prefix list holds specific S3 ranges (like `/16`s), which beat `0.0.0.0/0`.
2. **`nat-0a`.** The Singapore bucket's IPs are not in the Mumbai S3 prefix list. A gateway endpoint is same-Region only. You pay NAT per-GB fees (and cross-Region transfer).
3. **`nat-0a`**, at ~$0.056/GB NAT processing.
4. A **private IP of the endpoint ENI** (for example `10.1.16.40`). The **`local`** route (`10.1.0.0/16`) carries it. The NAT is no longer used for logs.

### Part C

- Gateway services: only `dynamodb` and `s3`. That's the interview tip in one command.
- Interface services: well over 100 (the exact number changes as AWS adds services).
- The prefix list has a handful of CIDRs. You never manage them; AWS keeps the list up to date.
- `endpoint_cost.py --gb 3000 --azs 3`: interface ≈ $58.47/month vs NAT data ≈ $168/month. Interface wins.

---

## 🟡 Lab 2: answers

**Step 2 (no endpoints):** `❌ B is not Online in SSM`. The SSM agent on B must call `ssm.ap-south-1.amazonaws.com`. That name resolves to a **public** IP, and the VPC has no route to the internet, so the agent can't register.

**Step 4:** three ENIs, `Interface type = vpc_endpoint`, owned by AWS ("Requester-managed: true"). You can't attach or delete them yourself; they live and die with the endpoint.

**Step 5 (SSM endpoints):**

```
--- 1. DNS ---
10.0.16.40      ssm.ap-south-1.amazonaws.com
--- 2. S3 ---
S3: FAILED (no path to S3)
--- 3. Internet ---
internet: TIMEOUT (expected: no IGW, no NAT)
```

- With **private DNS**, the *same public name* now returns the ENI's private IP. The agent and SDKs changed nothing.
- S3 still fails: SSM endpoints don't help S3. Each service needs its own endpoint.

**Step 7:** the route table now has `pl-78a54011 → vpce-…` (your ID differs). Gateway endpoints work **only** through routes. No ENI, no IP, no DNS change.

**Step 8:** `Hello from ShopFast lesson 2.8 - you reached S3 privately!` then `S3: OK`. The internet still times out: endpoints open a door to **one service**, not to the internet.

**Bonus (step 10):** Session Manager works because `ssmmessages` carries the shell's data channel. Without it, Run Command may work but sessions fail.

💡 **Senior tip:** this is exactly how ShopFast's PCI payments subnet works. The auditor checks one route table and sees no `0.0.0.0/0` at all.

---

## 🔴 Lab 3: answers

**Step 1:** 4 interface endpoints × 1 AZ × $0.013 × 730 h = **$37.96/month** (before data). The two gateway endpoints add $0.

**Step 2:** each app route table (`rt-app-a`, `rt-app-b`) has two prefix-list routes: one for S3, one for DynamoDB. Terraform attached the gateway endpoints to **every** app table, so no AZ is left out.

**Step 3, line by line:**

| Output | What allowed or blocked it |
|---|---|
| `10.0.16.x logs.ap-south-1.amazonaws.com` | `logs` interface endpoint, private DNS |
| `Hello from …receipts…` | IAM ✅ + endpoint policy ✅ + bucket policy (`aws:SourceVpce` matches) ✅ |
| `AccessDenied … BLOCKED-by-endpoint-policy` | IAM ✅ but the **endpoint policy** only lists the receipts bucket ❌ |
| `LOGS-OK` | `logs` endpoint + SG 443 + IAM on the log group |
| `NO-INTERNET` | No IGW, no NAT, and the SG has no `0.0.0.0/0` egress |

👉 **Three layers must all say yes:** IAM policy, endpoint policy, bucket policy. Any explicit deny wins.

**Step 4 (your laptop):** `AccessDenied` (explicit deny in a resource-based policy). Your request comes over the internet, so it carries no `aws:SourceVpce`. That's the point: **stolen keys are useless outside the VPC** for this bucket. Terraform can still manage the bucket because the policy only denies object reads/writes.

**Step 7 (SG rule removed):** the interface endpoint is still *Available*, DNS still returns `10.0.16.x`, but TCP 443 to the ENI is dropped. `create-log-stream` times out. This is the #1 real-world interface endpoint bug: "endpoint is green, app times out" = check the endpoint's security group.

**Step 8:** 10 services × 3 AZs × $0.013 × 730 = **$284.70/month**, plus ~$0.01/GB. For ShopFast prod this is cheap compared to sending ~60 TB/month through NAT (~$3,400). For a quiet dev VPC it is not: keep dev at 1 AZ and only the endpoints you need.

💡 **Senior tip:** in an organisation with many VPCs, put interface endpoints in a shared-services VPC and share them through Transit Gateway + Route 53 private hosted zones. Gateway endpoints can't be shared that way, but they are free, so add them to every VPC.
