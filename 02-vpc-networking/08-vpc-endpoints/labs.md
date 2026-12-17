# 2.8 VPC Endpoints & PrivateLink: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [notes.md](notes.md) read; AWS CLI v2 signed in with `aws configure sso`; permission to create IAM roles, VPCs and S3 buckets; Terraform ≥ 1.10 for Lab 3 |
| **Estimated cost** | Lab 1: **free**. Lab 2: 💰 ~$0.05–0.10 for one hour. Lab 3: 💰 ~$0.10–0.20 for one hour. |
| **Region** | `ap-south-1` (Mumbai) |

**🎓 Outcomes:** pick the right endpoint type, reach SSM and S3 from a subnet with **no internet at all**, and lock a bucket to your VPC.

> ⚠️ **Cost warning: interface endpoints are NOT free.** Each one bills ~$0.013 **per hour per AZ** (≈ $9.50/month per AZ) **plus** ~$0.01 per GB processed, from the minute it is created until you delete it. Lab 2 creates 3 of them, Lab 3 creates 4. **Gateway endpoints (S3, DynamoDB) are free.** Run every 🧹 Cleanup the same day, and set an [AWS Budget](https://console.aws.amazon.com/billing/home#/budgets) alert at $5 before you start.
>
> The scripts were checked offline only (shell syntax, Python compile, `terraform validate`). They have not been run against a live AWS account yet.

---

## 🟢 Lab 1 (Easy): Pick the endpoint and trace the packet (paper + free CLI)

**Goal:** choose the right endpoint for each ShopFast need, and read a route table that has one.

### Part A: pick the endpoint

For each need, write **Gateway**, **Interface**, **PrivateLink to a partner**, or **No endpoint (use NAT)**:

1. Order workers in a private subnet write receipts to S3 in Mumbai.
2. Cart service reads and writes DynamoDB in Mumbai.
3. ECS tasks in a no-NAT payments subnet pull images from ECR.
4. Admins open shells on private EC2 instances with Session Manager.
5. The on-premises warehouse system (over Direct Connect) uploads stock files to S3.
6. Checkout must call the payment partner "PayFastly", which offers its API as a PrivateLink service.
7. A small cron job calls a public weather API once an hour.
8. The analytics service sends 3 TB/month of clickstream to Kinesis Data Streams.

### Part B: trace the packet

ShopFast staging, route table `rt-app-a`:

| Destination | Target |
|---|---|
| `10.1.0.0/16` | local |
| `pl-78a54011` (S3, ap-south-1) | `vpce-0s3gw` |
| `0.0.0.0/0` | `nat-0a` |

Answer:

1. A task at `10.1.20.7` uploads to `s3://shopfast-staging-receipts` (Mumbai). Which target? Why, if `0.0.0.0/0` also matches?
2. The same task downloads from a bucket in **Singapore**. Which target?
3. The same task calls `logs.ap-south-1.amazonaws.com`, and there is no `logs` interface endpoint. Which target? What does it cost per GB?
4. You add a `logs` interface endpoint with private DNS on. Which IP does `logs.ap-south-1.amazonaws.com` resolve to now, and which route sends the packet?

### Part C: free, read-only CLI

```bash
export AWS_REGION=ap-south-1

# All services that offer a GATEWAY endpoint in Mumbai
aws ec2 describe-vpc-endpoint-services --filters Name=service-type,Values=Gateway \
  --query 'ServiceDetails[].ServiceName' --output text
# Expected: com.amazonaws.ap-south-1.dynamodb  com.amazonaws.ap-south-1.s3

# How many services offer an INTERFACE endpoint?
aws ec2 describe-vpc-endpoint-services --filters Name=service-type,Values=Interface \
  --query 'length(ServiceNames)'
# Expected: a number above 100

# The S3 prefix list (the "destination" of a gateway endpoint route)
aws ec2 describe-prefix-lists --filters Name=prefix-list-name,Values=com.amazonaws.ap-south-1.s3 \
  --query 'PrefixLists[0].[PrefixListId,length(Cidrs)]' --output text
# Expected: pl-78a54011  3    (ID and count may differ)

# Cost: when does an interface endpoint beat NAT?
python3 code/cli/endpoint_cost.py --gb 3000 --azs 3 --service kinesis-streams
```

### ✅ Expected result

8 + 4 short answers and the four CLI outputs. Check them in [solutions.md](solutions.md).

### 🧹 Cleanup

Nothing to clean. 🙂

---

## 🟡 Lab 2 (Medium): No NAT, no IGW: SSM through interface endpoints, S3 through a gateway endpoint 💰

**Goal:** prove that a server with **no internet at all** can still be managed (SSM) and read S3, and that the internet stays blocked.

This uses the **Demo VPC** and the **demo-private** subnet from earlier lessons, but this time the VPC has **no Internet Gateway and no NAT**. Instance B lives in `demo-private`. Everything is tagged `Project=shopfast-lab28`.

### Steps

1. Build the private-only Demo VPC, instance B and a lab bucket with `hello.txt`:
   ```bash
   cd code/cli && ./create-demo-vpc.sh
   ```
2. Test B **before** any endpoint (wait for it to finish, up to 8 minutes):
   ```bash
   ./test-from-b.sh
   ```
3. Add the 3 SSM **interface** endpoints (💰 billing starts now):
   ```bash
   ./add-ssm-endpoints.sh
   ```
   🖱️ *Console way:* **VPC → Endpoints → Create endpoint** → AWS services → `com.amazonaws.ap-south-1.ssm` (Interface) → Demo VPC → subnet `demo-private` → SG `shopfast-lab28-vpce` → **Enable private DNS** ✅. Repeat for `ssmmessages` and `ec2messages`.
4. Open **VPC → Network interfaces**. Find the 3 new ENIs. Write down their private IPs and "Interface type".
5. Test again:
   ```bash
   ./test-from-b.sh
   ```
6. Add the S3 **gateway** endpoint (free):
   ```bash
   ./add-s3-gateway-endpoint.sh
   ```
   🖱️ *Console way:* **Endpoints → Create endpoint** → `com.amazonaws.ap-south-1.s3` (**Gateway**) → Demo VPC → tick route table `demo-private`.
7. Look at the `demo-private` route table. What new route appeared?
8. Test a third time:
   ```bash
   ./test-from-b.sh
   ```
9. Run the audit:
   ```bash
   python3 endpoint_audit.py --vpc $(grep VPC_ID .lab28.env | cut -d= -f2)
   ```
10. Bonus: open **Systems Manager → Session Manager → Start session → demo-ec2-b**. You now have a shell on a server with no internet, no SSH and no public IP.

### ✅ Expected result

| After step | DNS for `ssm.ap-south-1.amazonaws.com` | S3 download | Internet |
|---|---|---|---|
| 2 (no endpoints) | n/a: `❌ B is not Online in SSM` | n/a | n/a |
| 5 (SSM endpoints) | `10.0.16.x` (private!) | `S3: FAILED (no path to S3)` | `TIMEOUT` |
| 8 (+ S3 gateway) | `10.0.16.x` | `Hello from ShopFast lesson 2.8 ...` `S3: OK` | `TIMEOUT` |

- Step 4: 3 ENIs with interface type `vpc_endpoint` and IPs in `10.0.16.0/20`.
- Step 7: a new route `pl-xxxx → vpce-xxxx`. No `0.0.0.0/0` route anywhere.
- Step 9: S3 ✅, DynamoDB ❌ (not created), 3 interface endpoints flagged "1 AZ only", ~$28/month.

### 🧹 Cleanup (do not skip: the 3 interface endpoints bill every hour)

```bash
./cleanup.sh
```

It deletes the endpoints (and waits), terminates B, empties and deletes the lab bucket, removes the IAM role, then deletes the SG, subnet, route table and VPC. Check:

```bash
aws ec2 describe-vpc-endpoints --filters Name=tag:Project,Values=shopfast-lab28 --query 'VpcEndpoints[].State'
# Expected: []  (or only "deleted")
```

---

## 🔴 Lab 3 (Real-world): ShopFast lockdown with Terraform 💰

**Goal:** the PCI auditor's request: *"Payments data in S3 must be usable **only** from the payments VPC, only for ShopFast buckets, and logs must not cross the internet."*

You will build: a private-only VPC, S3 + DynamoDB gateway endpoints **with endpoint policies**, interface endpoints for SSM and **CloudWatch Logs**, a `receipts` bucket that denies access **unless** `aws:SourceVpce` matches, a `blocked` bucket, and a test instance whose security group allows egress **only** to the endpoints.

### Steps

1. Deploy:
   ```bash
   cd code/terraform
   cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars   # edit both
   terraform init -backend-config=backend.hcl
   terraform plan -out tfplan       # read it: count the aws_vpc_endpoint resources
   terraform apply tfplan
   terraform output interface_endpoint_monthly_cost_usd
   ```
2. Look at one app route table (VPC console). Note the two prefix-list routes.
3. Wait ~3 minutes for the instance to register with SSM, then run the checks:
   ```bash
   CMD_ID=$(eval "$(terraform output -raw lab3_test_command)")
   sleep 15
   aws ssm get-command-invocation --command-id "$CMD_ID" \
     --instance-id "$(terraform output -raw test_instance_id)" --query StandardOutputContent --output text
   ```
4. From **your laptop**, try to read the receipts object:
   ```bash
   aws s3 cp "s3://$(terraform output -json buckets | jq -r .receipts)/hello.txt" -
   ```
5. Open **CloudWatch → Log groups → /shopfast/shopfast-lab28/app**. Find the stream the instance created.
6. Open **CloudWatch → Metrics → PrivateLinkEndpoints**. Find `BytesProcessed` for the `logs` endpoint.
7. **Break it on purpose:** in the console, edit the `shopfast-lab28-vpce` security group and remove the 443 inbound rule. Re-run step 3. What happens to the `logs` check? Put the rule back (or run `terraform apply` again: Terraform repairs the drift).
8. **Design question:** prod needs these endpoints in 3 AZs plus `ecr.api`, `ecr.dkr`, `monitoring`, `secretsmanager`, `kms`, `sts`. What does `interface_endpoint_monthly_cost_usd` become? (Change `terraform.tfvars`, run `terraform plan` only. **Do not apply.**)

### ✅ Expected result

- Step 1: `interface_endpoint_monthly_cost_usd = "37.96"` (4 endpoints × 1 AZ).
- Step 2: `pl-… → vpce-…` for S3 **and** for DynamoDB, in every app route table.
- Step 3:
  ```
  10.0.16.x       logs.ap-south-1.amazonaws.com
  Hello from shopfast-lab28-receipts-<ACCOUNT_ID>
  An error occurred (AccessDenied) ... BLOCKED-by-endpoint-policy
  LOGS-OK
  NO-INTERNET
  ```
- Step 4: `AccessDenied` with an **explicit deny in a resource-based policy**, even though you are an admin.
- Step 7: `create-log-stream` hangs, then fails (connect timeout). `PacketsDropped`/no connections on the endpoint.
- Step 8: 10 endpoints × 3 AZs ≈ **$284.70/month** before data.

### 🧹 Cleanup (interface endpoints bill every hour)

```bash
terraform destroy
aws ec2 describe-vpc-endpoints --filters Name=tag:Project,Values=shopfast-lab28 --query 'VpcEndpoints[].State'
# Expected: []  (or only "deleted")
```

`force_destroy = true` (lab default) lets Terraform delete the non-empty buckets. Keep `backend.hcl`/`terraform.tfvars` out of Git (they are in `.gitignore`).
